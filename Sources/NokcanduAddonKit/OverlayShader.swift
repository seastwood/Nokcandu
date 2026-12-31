import Foundation

/// The shader that draws a textured quad over a stream's frames: the controller overlay, on-screen notes and the
/// stream's statistics.
public enum OverlayShader {
    public static let source = """
    #include <metal_stdlib>
    using namespace metal;
    struct V { float4 position [[position]]; float2 uv; };
    vertex V overlay_vertex(uint id [[vertex_id]]) {
        float2 p = float2((id << 1) & 2, id & 2);
        V v; v.position = float4(p * 2 - 1, 0, 1); v.uv = float2(p.x, 1 - p.y); return v;
    }
    fragment float4 overlay_fragment(V in [[stage_in]], texture2d<float> t [[texture(0)]], sampler s [[sampler(0)]],
                                     constant float &opacity [[buffer(0)]]) {
        return t.sample(s, in.uv) * opacity;        // premultiplied
    }
    """
}
