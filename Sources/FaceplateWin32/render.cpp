// Direct3D 11 drawing of DeckScene's items, shown through DirectComposition so the window has per-pixel alpha.
// The passes match FaceplateRenderMetal: segments and labels add into a half-float scene, and into a grid mask that
// marks where segments and labels are, lit or not; a half-size copy of the scene is blurred into the bloom; one
// composite pass adds the bloom and scanlines and, with Background set to Panel, the glass panel over the blurred
// grid mask, so its shape stays put while the bars move. The shaders are the Metal ones in HLSL.
#include "internal.h"
#include <d3d11.h>
#include <dxgi1_3.h>
#include <dcomp.h>
#include <d3dcompiler.h>
#include <math.h>

static const char *kShaders = R"HLSL(
// Matches Orientation.allCases: up, right, down, left.
float2 rotate(float2 p, int orientation) {
    if (orientation == 1) return float2(p.y, -p.x);
    if (orientation == 2) return float2(-p.x, -p.y);
    if (orientation == 3) return float2(-p.y, p.x);
    return p;
}

// MARK: Segments

struct Cell { float2 uv0; float2 uv1; float4 color; };
StructuredBuffer<Cell> cells : register(t0);
cbuffer CellUniforms : register(b0) { float tilt; float glow; int cellOrientation; float corner; float hotCore; float3 cellPad; };
struct CellOut { float4 pos : SV_Position; float2 local : LOCAL; float4 color : COLOR; };
// The scene, and the grid mask that shapes the background panel.
struct SceneOut { float4 scene : SV_Target0; float4 mask : SV_Target1; };

// u runs across, v runs up. The floor narrows and rows shrink toward the far edge.
float2 project(float2 uv, float t) {
    float y = (uv.y - t * uv.y * uv.y / 2) / (1 - t / 2);
    float width = 0.9 * (1 - t * 0.6 * y);
    return float2((uv.x - 0.5) * width * 2, -0.9 + y * 1.76);
}

CellOut cellVS(uint vid : SV_VertexID, uint iid : SV_InstanceID) {
    Cell c = cells[iid];
    float2 cornerPos = float2(vid & 1, vid >> 1);
    float pad = 0.6;
    float2 local = lerp(float2(-1 - pad, -1 - pad), float2(1 + pad, 1 + pad), cornerPos);
    float2 uv = lerp(c.uv0, c.uv1, local * 0.5 + 0.5);
    CellOut o;
    o.pos = float4(rotate(project(uv, tilt), cellOrientation), 0, 1);
    o.local = local;
    o.color = c.color;
    return o;
}

SceneOut cellPS(CellOut i) {
    // Rounded-rectangle distance: negative inside the segment, positive outside.
    float r = clamp(corner, 0.0, 1.0);
    float2 q = abs(i.local) - (1.0 - r);
    float d = length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - r;
    float aa = fwidth(d);
    float body = 1.0 - smoothstep(-aa, aa, d);
    float halo = exp(-max(d, 0.0) * 4.0) * glow;

    // Lit segments, but not the faint unlit grid, whiten toward their centre.
    float3 rgb = i.color.rgb;
    float lit = step(0.3, i.color.a);
    float centre = 1.0 - clamp(length(i.local * float2(0.8, 1.0)), 0.0, 1.0);
    rgb = lerp(rgb, float3(1.0, 1.0, 1.0), hotCore * centre * centre * centre * lit);

    float a = i.color.a * max(body, halo);
    // The mask marks where segments are, lit or not and without halos, so the panel's shape never moves.
    SceneOut o;
    o.scene = float4(rgb * a, a);
    o.mask = i.color.a > 0.0 ? body : 0.0;
    return o;
}

// MARK: Labels

cbuffer LabelUniforms : register(b0) { float4 labelColor; int labelOrientation; float3 labelPad; };
Texture2D labelMask : register(t0);
SamplerState linearZero : register(s0);
struct UVOut { float4 pos : SV_Position; float2 uv : UV; };

UVOut labelVS(uint vid : SV_VertexID) {
    float2 cornerPos = float2(vid & 1, vid >> 1);
    UVOut o;
    o.pos = float4(rotate(cornerPos * 2.0 - 1.0, labelOrientation), 0, 1);
    o.uv = float2(cornerPos.x, 1.0 - cornerPos.y);
    return o;
}

// The labels also go into the grid mask, so the panel reaches under them.
SceneOut labelPS(UVOut i) {
    float coverage = labelMask.Sample(linearZero, i.uv).r;
    float a = coverage * labelColor.a;
    SceneOut o;
    o.scene = float4(labelColor.rgb * a, a);
    o.mask = coverage;
    return o;
}

// MARK: Full-screen passes

// One triangle that covers the target.
UVOut fullVS(uint vid : SV_VertexID) {
    float2 p = float2((vid << 1) & 2, vid & 2);
    UVOut o;
    o.pos = float4(p * 2.0 - 1.0, 0, 1);
    o.uv = float2(p.x, 1.0 - p.y);
    return o;
}

Texture2D source : register(t0);

// Halving with a linear sample at each new pixel's centre averages the four pixels under it.
float4 downPS(UVOut i) : SV_Target { return source.Sample(linearZero, i.uv); }

cbuffer BlurUniforms : register(b0) { float2 direction; float sigma; int radius; };

// One direction of a Gaussian blur. Pixels past the edge count as clear.
float4 blurPS(UVOut i) : SV_Target {
    uint w, h;
    source.GetDimensions(w, h);
    int2 p = int2(i.pos.xy);
    float4 sum = 0;
    float total = 0;
    [loop] for (int k = -radius; k <= radius; k++) {
        float weight = exp(-(k * k) / (2 * sigma * sigma));
        total += weight;
        int2 q = p + int2(direction) * k;
        if (q.x >= 0 && q.y >= 0 && q.x < (int)w && q.y < (int)h) sum += source.Load(int3(q, 0)) * weight;
    }
    return sum / total;
}

cbuffer PostUniforms : register(b0) {
    float4 background; int showBackground; float bloom; float scanlines; float glass;
    float scanlinePeriod; float edgeFade; float opacity; float postPad;
};
Texture2D scene : register(t0);
Texture2D bloomTexture : register(t1);
Texture2D gridTexture : register(t2);

float4 compositePS(UVOut i) : SV_Target {
    // The bloom fades out toward the window's edges, so a wide glow trails off instead of being cut in a line.
    uint w, h;
    scene.GetDimensions(w, h);
    float2 size = float2(w, h);
    float2 inside = min(i.pos.xy, size - i.pos.xy);
    float edge = smoothstep(0.0, edgeFade, min(inside.x, inside.y));
    float4 blurred = bloomTexture.Sample(linearZero, i.uv);
    float4 lit = scene.Sample(linearZero, i.uv) + blurred * bloom * edge;

    // Values past 1 come from overlapping glow. Push them toward white instead of clipping the hue.
    float hot = max(max(lit.r, lit.g), lit.b);
    if (hot > 1.0) {
        lit.rgb = lerp(lit.rgb / hot, float3(1.0, 1.0, 1.0), clamp((hot - 1.0) * 0.15, 0.0, 0.35));
    }

    // Faint horizontal lines, a few pixels apart, like the display's row structure.
    float row = 0.5 + 0.5 * cos(i.pos.y * 6.2831853 / scanlinePeriod);
    lit.rgb *= 1.0 - scanlines * row;
    float a = clamp(lit.a, 0.0, 1.0);

    if (showBackground == 0) {
        // Premultiplied. Light brighter than its own alpha adds onto the desktop, the way a glow should.
        return float4(lit.rgb, a) * opacity;
    }

    // Dark glass behind the floor: it covers the blurred grid mask and fades out with it, so it follows the
    // floor's shape and stays put while the bars move. A soft diagonal sheen across the top and darker edges.
    float cover = smoothstep(0.0, 0.3, gridTexture.Sample(linearZero, i.uv).r) * edge * edge;
    float3 panel = background.rgb;
    float2 c = i.uv - 0.5;
    float vignette = 1.0 - dot(c, c) * 1.2 * glass;
    float sheen = smoothstep(0.55, 0.0, i.uv.y + i.uv.x * 0.25) * 0.09 * glass;
    panel = panel * vignette + sheen;
    float back = cover * (1.0 - a);
    return float4(panel * back + lit.rgb, a + back) * opacity;
}
)HLSL";

struct CellUniforms { float tilt, glow; int32_t orientation; float corner, hotCore, pad[3]; };
struct LabelUniforms { float color[4]; int32_t orientation; float pad[3]; };
struct BlurUniforms { float direction[2]; float sigma; int32_t radius; };
struct PostUniforms {
    float background[4];
    int32_t showBackground;
    float bloom, scanlines, glass, scanlinePeriod, edgeFade, opacity, pad;
};

struct Target {
    ID3D11Texture2D *texture = nullptr;
    ID3D11RenderTargetView *rtv = nullptr;
    ID3D11ShaderResourceView *srv = nullptr;
    int width = 0, height = 0;
    void release() { fp_release(srv); fp_release(rtv); fp_release(texture); }
};

static const int kMaxCells = 128 * 64;
static const int kMaxLabels = 64;
/// The panel's edge is as soft as the Head Unit look's bloom, whatever the theme's bloom radius. Matches PostProcess.
static const float kPanelSoftness = 12;

struct FPRenderer {
    HWND hwnd = nullptr;
    ID3D11Device *device = nullptr;
    ID3D11DeviceContext *context = nullptr;
    IDXGISwapChain1 *swapChain = nullptr;
    IDCompositionDevice *composition = nullptr;
    IDCompositionTarget *compositionTarget = nullptr;
    IDCompositionVisual *visual = nullptr;
    ID3D11RenderTargetView *backBuffer = nullptr;
    int width = 0, height = 0;
    Target scene, half, blurTemp, bloom;
    // The grid mask, drawn beside the scene, and its blur. The blur borrows half and blurTemp after the bloom.
    Target grid, gridBlur;

    ID3D11VertexShader *cellVS = nullptr, *labelVS = nullptr, *fullVS = nullptr;
    ID3D11PixelShader *cellPS = nullptr, *labelPS = nullptr, *downPS = nullptr, *blurPS = nullptr, *compositePS = nullptr;
    ID3D11Buffer *cellBuffer = nullptr;
    ID3D11ShaderResourceView *cellView = nullptr;
    ID3D11Buffer *cellUniforms = nullptr, *labelUniforms = nullptr, *blurUniforms = nullptr, *postUniforms = nullptr;
    ID3D11BlendState *additive = nullptr;
    ID3D11RasterizerState *noCull = nullptr;
    ID3D11SamplerState *sampler = nullptr;

    // The label mask is redrawn only when the text, positions or size change.
    ID3D11ShaderResourceView *mask = nullptr;
    int maskWidth = 0, maskHeight = 0, maskCount = 0;
    char *maskTexts = nullptr;
    double maskPositions[kMaxLabels] = {};
};

static HRESULT compile(FPRenderer *r, const char *entry, const char *profile, ID3DBlob **blob, char *error, int32_t length) {
    ID3DBlob *messages = nullptr;
    HRESULT hr = D3DCompile(kShaders, strlen(kShaders), "faceplate.hlsl", NULL, NULL, entry, profile,
                            D3DCOMPILE_OPTIMIZATION_LEVEL3, 0, blob, &messages);
    if (FAILED(hr) && error && length > 0) {
        _snprintf_s(error, (size_t)length, _TRUNCATE, "Shader %s failed: %s", entry,
                    messages ? (const char *)messages->GetBufferPointer() : "unknown error");
    }
    fp_release(messages);
    return hr;
}

static HRESULT vertex_shader(FPRenderer *r, const char *entry, ID3D11VertexShader **out, char *error, int32_t length) {
    ID3DBlob *blob = nullptr;
    HRESULT hr = compile(r, entry, "vs_5_0", &blob, error, length);
    if (SUCCEEDED(hr)) hr = r->device->CreateVertexShader(blob->GetBufferPointer(), blob->GetBufferSize(), NULL, out);
    fp_release(blob);
    return hr;
}

static HRESULT pixel_shader(FPRenderer *r, const char *entry, ID3D11PixelShader **out, char *error, int32_t length) {
    ID3DBlob *blob = nullptr;
    HRESULT hr = compile(r, entry, "ps_5_0", &blob, error, length);
    if (SUCCEEDED(hr)) hr = r->device->CreatePixelShader(blob->GetBufferPointer(), blob->GetBufferSize(), NULL, out);
    fp_release(blob);
    return hr;
}

static ID3D11Buffer *constant_buffer(FPRenderer *r, UINT size) {
    D3D11_BUFFER_DESC desc = {};
    desc.ByteWidth = (size + 15) & ~15u;
    desc.Usage = D3D11_USAGE_DEFAULT;
    desc.BindFlags = D3D11_BIND_CONSTANT_BUFFER;
    ID3D11Buffer *buffer = nullptr;
    r->device->CreateBuffer(&desc, NULL, &buffer);
    return buffer;
}

static HRESULT create_device(FPRenderer *r) {
    D3D_FEATURE_LEVEL levels[] = {D3D_FEATURE_LEVEL_11_1, D3D_FEATURE_LEVEL_11_0};
    UINT flags = D3D11_CREATE_DEVICE_BGRA_SUPPORT;
    HRESULT hr = D3D11CreateDevice(NULL, D3D_DRIVER_TYPE_HARDWARE, NULL, flags, levels, 2, D3D11_SDK_VERSION,
                                   &r->device, NULL, &r->context);
    // Older drivers reject 11_1 in the list.
    if (hr == E_INVALIDARG)
        hr = D3D11CreateDevice(NULL, D3D_DRIVER_TYPE_HARDWARE, NULL, flags, levels + 1, 1, D3D11_SDK_VERSION,
                               &r->device, NULL, &r->context);
    // No usable GPU, such as in a virtual machine: draw on the CPU.
    if (FAILED(hr))
        hr = D3D11CreateDevice(NULL, D3D_DRIVER_TYPE_WARP, NULL, flags, levels + 1, 1, D3D11_SDK_VERSION,
                               &r->device, NULL, &r->context);
    return hr;
}

static void client_size(HWND hwnd, int *w, int *h) {
    RECT rect;
    GetClientRect(hwnd, &rect);
    *w = rect.right - rect.left > 0 ? rect.right - rect.left : 1;
    *h = rect.bottom - rect.top > 0 ? rect.bottom - rect.top : 1;
}

static HRESULT create_swap_chain(FPRenderer *r, char *error, int32_t length) {
    IDXGIDevice *dxgiDevice = nullptr;
    IDXGIAdapter *adapter = nullptr;
    IDXGIFactory2 *factory = nullptr;
    HRESULT hr = r->device->QueryInterface(__uuidof(IDXGIDevice), (void **)&dxgiDevice);
    if (SUCCEEDED(hr)) hr = dxgiDevice->GetAdapter(&adapter);
    if (SUCCEEDED(hr)) hr = adapter->GetParent(__uuidof(IDXGIFactory2), (void **)&factory);

    client_size(r->hwnd, &r->width, &r->height);
    DXGI_SWAP_CHAIN_DESC1 desc = {};
    desc.Width = (UINT)r->width;
    desc.Height = (UINT)r->height;
    desc.Format = DXGI_FORMAT_B8G8R8A8_UNORM;
    desc.SampleDesc.Count = 1;
    desc.BufferUsage = DXGI_USAGE_RENDER_TARGET_OUTPUT;
    desc.BufferCount = 2;
    desc.Scaling = DXGI_SCALING_STRETCH;
    desc.SwapEffect = DXGI_SWAP_EFFECT_FLIP_SEQUENTIAL;
    desc.AlphaMode = DXGI_ALPHA_MODE_PREMULTIPLIED;
    if (SUCCEEDED(hr)) hr = factory->CreateSwapChainForComposition(r->device, &desc, NULL, &r->swapChain);
    if (FAILED(hr)) fp_error(error, length, "Couldn't create the swap chain", hr);

    if (SUCCEEDED(hr)) hr = DCompositionCreateDevice(dxgiDevice, __uuidof(IDCompositionDevice), (void **)&r->composition);
    if (SUCCEEDED(hr)) hr = r->composition->CreateTargetForHwnd(r->hwnd, TRUE, &r->compositionTarget);
    if (SUCCEEDED(hr)) hr = r->composition->CreateVisual(&r->visual);
    if (SUCCEEDED(hr)) hr = r->visual->SetContent(r->swapChain);
    if (SUCCEEDED(hr)) hr = r->compositionTarget->SetRoot(r->visual);
    if (SUCCEEDED(hr)) hr = r->composition->Commit();
    if (FAILED(hr) && error && !error[0]) fp_error(error, length, "Couldn't set up DirectComposition", hr);

    fp_release(factory);
    fp_release(adapter);
    fp_release(dxgiDevice);
    return hr;
}

FPRenderer *fp_renderer_create(HWND hwnd, char *error, int32_t length) {
    if (error && length > 0) error[0] = 0;
    FPRenderer *r = new FPRenderer();
    r->hwnd = hwnd;
    HRESULT hr = create_device(r);
    if (FAILED(hr)) {
        fp_error(error, length, "Direct3D 11 isn't available", hr);
        fp_renderer_destroy(r);
        return nullptr;
    }
    if (FAILED(create_swap_chain(r, error, length))) {
        fp_renderer_destroy(r);
        return nullptr;
    }

    if (FAILED(vertex_shader(r, "cellVS", &r->cellVS, error, length)) ||
        FAILED(pixel_shader(r, "cellPS", &r->cellPS, error, length)) ||
        FAILED(vertex_shader(r, "labelVS", &r->labelVS, error, length)) ||
        FAILED(pixel_shader(r, "labelPS", &r->labelPS, error, length)) ||
        FAILED(vertex_shader(r, "fullVS", &r->fullVS, error, length)) ||
        FAILED(pixel_shader(r, "downPS", &r->downPS, error, length)) ||
        FAILED(pixel_shader(r, "blurPS", &r->blurPS, error, length)) ||
        FAILED(pixel_shader(r, "compositePS", &r->compositePS, error, length))) {
        fp_renderer_destroy(r);
        return nullptr;
    }

    D3D11_BUFFER_DESC cells = {};
    cells.ByteWidth = sizeof(FPCell) * kMaxCells;
    cells.Usage = D3D11_USAGE_DYNAMIC;
    cells.BindFlags = D3D11_BIND_SHADER_RESOURCE;
    cells.CPUAccessFlags = D3D11_CPU_ACCESS_WRITE;
    cells.MiscFlags = D3D11_RESOURCE_MISC_BUFFER_STRUCTURED;
    cells.StructureByteStride = sizeof(FPCell);
    r->device->CreateBuffer(&cells, NULL, &r->cellBuffer);
    D3D11_SHADER_RESOURCE_VIEW_DESC view = {};
    view.Format = DXGI_FORMAT_UNKNOWN;
    view.ViewDimension = D3D11_SRV_DIMENSION_BUFFER;
    view.Buffer.NumElements = kMaxCells;
    if (r->cellBuffer) r->device->CreateShaderResourceView(r->cellBuffer, &view, &r->cellView);

    r->cellUniforms = constant_buffer(r, sizeof(CellUniforms));
    r->labelUniforms = constant_buffer(r, sizeof(LabelUniforms));
    r->blurUniforms = constant_buffer(r, sizeof(BlurUniforms));
    r->postUniforms = constant_buffer(r, sizeof(PostUniforms));

    D3D11_BLEND_DESC blend = {};
    D3D11_RENDER_TARGET_BLEND_DESC &a = blend.RenderTarget[0];
    a.BlendEnable = TRUE;
    a.SrcBlend = a.DestBlend = a.SrcBlendAlpha = a.DestBlendAlpha = D3D11_BLEND_ONE;
    a.BlendOp = a.BlendOpAlpha = D3D11_BLEND_OP_ADD;
    a.RenderTargetWriteMask = D3D11_COLOR_WRITE_ENABLE_ALL;
    r->device->CreateBlendState(&blend, &r->additive);

    D3D11_RASTERIZER_DESC raster = {};
    raster.FillMode = D3D11_FILL_SOLID;
    raster.CullMode = D3D11_CULL_NONE;
    raster.DepthClipEnable = TRUE;
    r->device->CreateRasterizerState(&raster, &r->noCull);

    D3D11_SAMPLER_DESC sampler = {};
    sampler.Filter = D3D11_FILTER_MIN_MAG_MIP_LINEAR;
    sampler.AddressU = sampler.AddressV = sampler.AddressW = D3D11_TEXTURE_ADDRESS_BORDER;
    sampler.MaxLOD = D3D11_FLOAT32_MAX;
    r->device->CreateSamplerState(&sampler, &r->sampler);

    if (!r->cellView || !r->cellUniforms || !r->labelUniforms || !r->blurUniforms || !r->postUniforms || !r->additive ||
        !r->noCull || !r->sampler) {
        fp_error(error, length, "Couldn't create Direct3D resources", E_FAIL);
        fp_renderer_destroy(r);
        return nullptr;
    }
    return r;
}

void fp_renderer_destroy(FPRenderer *r) {
    if (!r) return;
    r->scene.release();
    r->half.release();
    r->blurTemp.release();
    r->bloom.release();
    r->grid.release();
    r->gridBlur.release();
    fp_release(r->mask);
    free(r->maskTexts);
    fp_release(r->sampler);
    fp_release(r->noCull);
    fp_release(r->additive);
    fp_release(r->postUniforms);
    fp_release(r->blurUniforms);
    fp_release(r->labelUniforms);
    fp_release(r->cellUniforms);
    fp_release(r->cellView);
    fp_release(r->cellBuffer);
    fp_release(r->compositePS);
    fp_release(r->blurPS);
    fp_release(r->downPS);
    fp_release(r->fullVS);
    fp_release(r->labelPS);
    fp_release(r->labelVS);
    fp_release(r->cellPS);
    fp_release(r->cellVS);
    fp_release(r->backBuffer);
    fp_release(r->visual);
    fp_release(r->compositionTarget);
    fp_release(r->composition);
    fp_release(r->swapChain);
    fp_release(r->context);
    fp_release(r->device);
    delete r;
}

static bool make_target(FPRenderer *r, Target &t, int w, int h) {
    t.release();
    D3D11_TEXTURE2D_DESC desc = {};
    desc.Width = (UINT)w;
    desc.Height = (UINT)h;
    desc.MipLevels = 1;
    desc.ArraySize = 1;
    desc.Format = DXGI_FORMAT_R16G16B16A16_FLOAT;
    desc.SampleDesc.Count = 1;
    desc.Usage = D3D11_USAGE_DEFAULT;
    desc.BindFlags = D3D11_BIND_RENDER_TARGET | D3D11_BIND_SHADER_RESOURCE;
    if (FAILED(r->device->CreateTexture2D(&desc, NULL, &t.texture))) return false;
    r->device->CreateRenderTargetView(t.texture, NULL, &t.rtv);
    r->device->CreateShaderResourceView(t.texture, NULL, &t.srv);
    t.width = w;
    t.height = h;
    if (!t.rtv || !t.srv) return false;
    // New textures aren't guaranteed to be clear, and the bloom is sampled even on frames that skip the blur.
    float clear[4] = {0, 0, 0, 0};
    r->context->ClearRenderTargetView(t.rtv, clear);
    return true;
}

/// Follows the window's size: the swap chain and every intermediate texture.
static bool fit_to_window(FPRenderer *r) {
    int w, h;
    client_size(r->hwnd, &w, &h);
    if (w != r->width || h != r->height) {
        fp_release(r->backBuffer);
        r->context->OMSetRenderTargets(0, NULL, NULL);
        if (FAILED(r->swapChain->ResizeBuffers(0, (UINT)w, (UINT)h, DXGI_FORMAT_UNKNOWN, 0))) return false;
        r->width = w;
        r->height = h;
    }
    if (!r->backBuffer) {
        ID3D11Texture2D *buffer = nullptr;
        if (FAILED(r->swapChain->GetBuffer(0, __uuidof(ID3D11Texture2D), (void **)&buffer))) return false;
        r->device->CreateRenderTargetView(buffer, NULL, &r->backBuffer);
        fp_release(buffer);
        if (!r->backBuffer) return false;
    }
    if (r->scene.width != w || r->scene.height != h) {
        int hw = w / 2 > 0 ? w / 2 : 1, hh = h / 2 > 0 ? h / 2 : 1;
        if (!make_target(r, r->scene, w, h) || !make_target(r, r->half, hw, hh) || !make_target(r, r->blurTemp, hw, hh) ||
            !make_target(r, r->bloom, hw, hh) || !make_target(r, r->grid, w, h) || !make_target(r, r->gridBlur, hw, hh)) {
            r->scene.width = 0;
            return false;
        }
    }
    return true;
}

static void set_viewport(FPRenderer *r, float x, float y, float w, float h) {
    D3D11_VIEWPORT viewport = {x, y, w, h, 0, 1};
    r->context->RSSetViewports(1, &viewport);
}

static void unbind_resources(FPRenderer *r) {
    ID3D11ShaderResourceView *none[3] = {nullptr, nullptr, nullptr};
    r->context->PSSetShaderResources(0, 3, none);
    r->context->VSSetShaderResources(0, 1, none);
}

int32_t fp_renderer_begin(FPRenderer *r) {
    if (!fit_to_window(r)) return 0;
    float clear[4] = {0, 0, 0, 0};
    r->context->ClearRenderTargetView(r->scene.rtv, clear);
    r->context->ClearRenderTargetView(r->grid.rtv, clear);
    ID3D11RenderTargetView *targets[2] = {r->scene.rtv, r->grid.rtv};
    r->context->OMSetRenderTargets(2, targets, NULL);
    float factor[4] = {1, 1, 1, 1};
    r->context->OMSetBlendState(r->additive, factor, 0xFFFFFFFF);
    r->context->RSSetState(r->noCull);
    r->context->IASetInputLayout(NULL);
    r->context->PSSetSamplers(0, 1, &r->sampler);
    return 1;
}

/// Viewports have their origin at the bottom left. Direct3D's start at the top left.
static void set_item_viewport(FPRenderer *r, FPViewport v) {
    set_viewport(r, (float)(v.x * r->width), (float)((1 - v.y - v.height) * r->height), (float)(v.width * r->width),
                 (float)(v.height * r->height));
}

void fp_renderer_cells(FPRenderer *r, FPViewport viewport, const FPCell *cells, int32_t count, FPCellStyle style) {
    if (count <= 0) return;
    if (count > kMaxCells) count = kMaxCells;
    D3D11_MAPPED_SUBRESOURCE mapped;
    if (FAILED(r->context->Map(r->cellBuffer, 0, D3D11_MAP_WRITE_DISCARD, 0, &mapped))) return;
    memcpy(mapped.pData, cells, sizeof(FPCell) * (size_t)count);
    r->context->Unmap(r->cellBuffer, 0);

    CellUniforms u = {style.tilt, style.glow, style.orientation, style.corner, style.hotCore, {0, 0, 0}};
    r->context->UpdateSubresource(r->cellUniforms, 0, NULL, &u, 0, 0);
    set_item_viewport(r, viewport);
    r->context->IASetPrimitiveTopology(D3D11_PRIMITIVE_TOPOLOGY_TRIANGLESTRIP);
    r->context->VSSetShader(r->cellVS, NULL, 0);
    r->context->VSSetShaderResources(0, 1, &r->cellView);
    r->context->VSSetConstantBuffers(0, 1, &r->cellUniforms);
    r->context->PSSetShader(r->cellPS, NULL, 0);
    r->context->PSSetConstantBuffers(0, 1, &r->cellUniforms);
    r->context->DrawInstanced(4, (UINT)count, 0, 0);
}

/// White text in an 8-bit mask, the deck's own unrotated size. Positions follow the spectrum floor's front edge,
/// which spans the middle 90% of the deck's width.
static ID3D11ShaderResourceView *rasterise_labels(FPRenderer *r, int w, int h, const char *texts, const double *positions,
                                                  int32_t count) {
    BITMAPINFO info = {};
    info.bmiHeader.biSize = sizeof(info.bmiHeader);
    info.bmiHeader.biWidth = w;
    info.bmiHeader.biHeight = -h;
    info.bmiHeader.biPlanes = 1;
    info.bmiHeader.biBitCount = 32;
    info.bmiHeader.biCompression = BI_RGB;
    HDC dc = CreateCompatibleDC(NULL);
    void *bits = nullptr;
    HBITMAP bitmap = CreateDIBSection(dc, &info, DIB_RGB_COLORS, &bits, NULL, 0);
    if (!bitmap) {
        DeleteDC(dc);
        return nullptr;
    }
    HGDIOBJ oldBitmap = SelectObject(dc, bitmap);
    memset(bits, 0, (size_t)w * h * 4);
    HFONT font = CreateFontW(-(int)lround(h * 0.62), 0, 0, 0, FW_SEMIBOLD, FALSE, FALSE, FALSE, DEFAULT_CHARSET,
                             OUT_TT_PRECIS, CLIP_DEFAULT_PRECIS, ANTIALIASED_QUALITY, FIXED_PITCH | FF_MODERN, L"Consolas");
    HGDIOBJ oldFont = SelectObject(dc, font);
    SetTextColor(dc, RGB(255, 255, 255));
    SetBkMode(dc, TRANSPARENT);
    SetTextCharacterExtra(dc, (int)lround(h * 0.02));

    wchar_t *all = fp_widen(texts);
    wchar_t *line = all;
    for (int32_t i = 0; i < count && line; i++) {
        wchar_t *next = wcschr(line, L'\n');
        if (next) *next = 0;
        int n = (int)wcslen(line);
        SIZE size;
        GetTextExtentPoint32W(dc, line, n, &size);
        double x = (0.05 + 0.9 * positions[i]) * w - size.cx / 2.0;
        x = fmin(fmax(0, x), (double)(w - size.cx));
        TextOutW(dc, (int)lround(x), (h - size.cy) / 2, line, n);
        line = next ? next + 1 : nullptr;
    }
    free(all);
    GdiFlush();

    uint8_t *mask = (uint8_t *)malloc((size_t)w * h);
    const uint8_t *pixels = (const uint8_t *)bits;
    for (int i = 0; i < w * h; i++) mask[i] = pixels[i * 4 + 1];
    SelectObject(dc, oldFont);
    SelectObject(dc, oldBitmap);
    DeleteObject(font);
    DeleteObject(bitmap);
    DeleteDC(dc);

    D3D11_TEXTURE2D_DESC desc = {};
    desc.Width = (UINT)w;
    desc.Height = (UINT)h;
    desc.MipLevels = 1;
    desc.ArraySize = 1;
    desc.Format = DXGI_FORMAT_R8_UNORM;
    desc.SampleDesc.Count = 1;
    desc.Usage = D3D11_USAGE_IMMUTABLE;
    desc.BindFlags = D3D11_BIND_SHADER_RESOURCE;
    D3D11_SUBRESOURCE_DATA data = {mask, (UINT)w, 0};
    ID3D11Texture2D *texture = nullptr;
    ID3D11ShaderResourceView *view = nullptr;
    if (SUCCEEDED(r->device->CreateTexture2D(&desc, &data, &texture))) r->device->CreateShaderResourceView(texture, NULL, &view);
    fp_release(texture);
    free(mask);
    return view;
}

void fp_renderer_labels(FPRenderer *r, FPViewport viewport, const char *texts, const double *positions, int32_t count,
                        const float color[4], int32_t orientation) {
    if (count <= 0) return;
    if (count > kMaxLabels) count = kMaxLabels;
    // In vertical orientations the text is laid out in the deck's own unrotated space and turned with the deck.
    int vw = (int)(viewport.width * r->width), vh = (int)(viewport.height * r->height);
    bool vertical = orientation == 1 || orientation == 3;
    int w = vertical ? vh : vw, h = vertical ? vw : vh;
    if (w <= 0 || h <= 0) return;

    bool same = r->mask && r->maskWidth == w && r->maskHeight == h && r->maskCount == count && r->maskTexts &&
                strcmp(r->maskTexts, texts) == 0 && memcmp(r->maskPositions, positions, sizeof(double) * count) == 0;
    if (!same) {
        fp_release(r->mask);
        r->mask = rasterise_labels(r, w, h, texts, positions, count);
        free(r->maskTexts);
        r->maskTexts = _strdup(texts);
        memcpy(r->maskPositions, positions, sizeof(double) * count);
        r->maskWidth = w;
        r->maskHeight = h;
        r->maskCount = count;
    }
    if (!r->mask) return;

    LabelUniforms u = {{color[0], color[1], color[2], color[3]}, orientation, {0, 0, 0}};
    r->context->UpdateSubresource(r->labelUniforms, 0, NULL, &u, 0, 0);
    set_item_viewport(r, viewport);
    r->context->IASetPrimitiveTopology(D3D11_PRIMITIVE_TOPOLOGY_TRIANGLESTRIP);
    r->context->VSSetShader(r->labelVS, NULL, 0);
    r->context->VSSetConstantBuffers(0, 1, &r->labelUniforms);
    r->context->PSSetShader(r->labelPS, NULL, 0);
    r->context->PSSetConstantBuffers(0, 1, &r->labelUniforms);
    r->context->PSSetShaderResources(0, 1, &r->mask);
    r->context->Draw(4, 0);
}

static void full_pass(FPRenderer *r, Target &into, ID3D11PixelShader *shader, ID3D11ShaderResourceView *from) {
    unbind_resources(r);
    r->context->OMSetRenderTargets(1, &into.rtv, NULL);
    set_viewport(r, 0, 0, (float)into.width, (float)into.height);
    r->context->PSSetShader(shader, NULL, 0);
    r->context->PSSetShaderResources(0, 1, &from);
    r->context->Draw(3, 0);
}

static void blur_pass(FPRenderer *r, Target &into, ID3D11ShaderResourceView *from, float dx, float dy, float sigma) {
    int radius = (int)ceilf(sigma * 3);
    if (radius > 64) radius = 64;
    BlurUniforms u = {{dx, dy}, sigma, radius};
    r->context->UpdateSubresource(r->blurUniforms, 0, NULL, &u, 0, 0);
    r->context->PSSetConstantBuffers(0, 1, &r->blurUniforms);
    full_pass(r, into, r->blurPS, from);
}

void fp_renderer_end(FPRenderer *r, FPPost post) {
    float scale = GetDpiForWindow(r->hwnd) / 96.0f;
    r->context->OMSetBlendState(NULL, NULL, 0xFFFFFFFF);
    r->context->IASetPrimitiveTopology(D3D11_PRIMITIVE_TOPOLOGY_TRIANGLELIST);
    r->context->VSSetShader(r->fullVS, NULL, 0);

    if (post.bloom > 0) {
        full_pass(r, r->half, r->downPS, r->scene.srv);
        // The blur runs on the half-size copy, so its sigma is in half-size pixels.
        float sigma = fmaxf(0.5f, post.bloomRadius * scale / 2);
        blur_pass(r, r->blurTemp, r->half.srv, 1, 0, sigma);
        blur_pass(r, r->bloom, r->blurTemp.srv, 0, 1, sigma);
    }
    if (post.showBackground) {
        full_pass(r, r->half, r->downPS, r->grid.srv);
        float sigma = fmaxf(0.5f, kPanelSoftness * scale / 2);
        blur_pass(r, r->blurTemp, r->half.srv, 1, 0, sigma);
        blur_pass(r, r->gridBlur, r->blurTemp.srv, 0, 1, sigma);
    }

    PostUniforms u = {};
    memcpy(u.background, post.background, sizeof(u.background));
    u.showBackground = post.showBackground;
    u.bloom = post.bloom;
    u.scanlines = post.scanlines;
    u.glass = post.glass;
    u.scanlinePeriod = 3 * scale;
    u.edgeFade = fmaxf(1, post.bloomRadius * scale);
    u.opacity = post.opacity;
    r->context->UpdateSubresource(r->postUniforms, 0, NULL, &u, 0, 0);

    unbind_resources(r);
    r->context->OMSetRenderTargets(1, &r->backBuffer, NULL);
    set_viewport(r, 0, 0, (float)r->width, (float)r->height);
    r->context->PSSetShader(r->compositePS, NULL, 0);
    r->context->PSSetConstantBuffers(0, 1, &r->postUniforms);
    ID3D11ShaderResourceView *inputs[3] = {r->scene.srv, r->bloom.srv, r->gridBlur.srv};
    r->context->PSSetShaderResources(0, 3, inputs);
    r->context->Draw(3, 0);
    unbind_resources(r);
    r->swapChain->Present(0, 0);
}
