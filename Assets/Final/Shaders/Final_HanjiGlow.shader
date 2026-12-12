// Mid_HanjiGlow 복사, DoF·데칼용 DepthOnly/DepthNormals 패스 추가
// 창호지 발광 셰이더 — 조명 계산 없음, 양면 렌더링
Shader "CG/Final_HanjiGlow"
{
    Properties
    {
        [HDR]
        _CoreColor      ("중심 색 (HDR)", Color)       = (1.0, 0.698, 0.341, 1)
        [HDR]
        _EdgeColor      ("가장자리 색 (HDR)", Color)   = (0.627, 0.353, 0.208, 1)
        _GlowIntensity  ("발광 세기", Float)           = 1.3
        _InnerSideFactor("안쪽면 밝기 배율", Range(0,1)) = 0.5
        _HanjiMap       ("한지 결 텍스처", 2D)         = "white" {}
        _HanjiTiling    ("한지 타일링", Float)         = 2.0
        _HanjiStrength  ("한지 결 강도", Range(0,1))   = 0.3
    }

    SubShader
    {
        Tags { "RenderType"="Opaque" "RenderPipeline"="UniversalPipeline" }

        Pass
        {
            Name "ForwardLit"
            Tags { "LightMode"="UniversalForward" }
            Cull Off

            HLSLPROGRAM
            #pragma vertex vert
            #pragma fragment frag
            #pragma multi_compile_fog

            #include "Packages/com.unity.render-pipelines.universal/ShaderLibrary/Core.hlsl"

            TEXTURE2D(_HanjiMap); SAMPLER(sampler_HanjiMap);
            float4 _CoreColor, _EdgeColor;
            float  _GlowIntensity, _InnerSideFactor;
            float  _HanjiTiling, _HanjiStrength;

            struct v2f
            {
                float4 positionCS : SV_POSITION;
                float2 uv         : TEXCOORD0;
                float  fogFactor  : TEXCOORD1;
            };

            v2f vert(float3 posOS : POSITION, float2 uv : TEXCOORD0)
            {
                v2f o;
                o.positionCS = TransformObjectToHClip(posOS);
                o.uv         = uv;
                o.fogFactor  = ComputeFogFactor(o.positionCS.z);
                return o;
            }

            float4 frag(v2f i, bool front : SV_IsFrontFace) : SV_Target
            {
                float2 center2d    = abs(i.uv - 0.5);
                float  centerFactor = 1.0 - 2.0 * max(center2d.x, center2d.y);
                float  hanji = SAMPLE_TEXTURE2D(_HanjiMap, sampler_HanjiMap, i.uv * _HanjiTiling).r;
                float3 col = lerp(_EdgeColor.rgb, _CoreColor.rgb, saturate(centerFactor));
                col *= lerp(1.0, hanji, _HanjiStrength);
                col *= _GlowIntensity;
                col *= front ? 1.0 : _InnerSideFactor;
                return float4(MixFog(col, i.fogFactor), 1.0);
            }
            ENDHLSL
        }

        // ShadowCaster 없음 — 패널 그림자 없음 (Mid와 동일)

        Pass
        {
            Name "DepthOnly"
            Tags { "LightMode"="DepthOnly" }
            ColorMask 0
            ZWrite On
            Cull Off

            HLSLPROGRAM
            #pragma vertex vertDepth
            #pragma fragment fragDepth
            #include "Packages/com.unity.render-pipelines.universal/ShaderLibrary/Core.hlsl"

            float4 vertDepth(float3 posOS : POSITION) : SV_POSITION
            {
                return TransformObjectToHClip(posOS);
            }
            half4 fragDepth() : SV_Target { return 0; }
            ENDHLSL
        }

        Pass
        {
            Name "DepthNormals"
            Tags { "LightMode"="DepthNormals" }
            ZWrite On
            Cull Off

            HLSLPROGRAM
            #pragma vertex vertDN
            #pragma fragment fragDN
            #include "Packages/com.unity.render-pipelines.universal/ShaderLibrary/Core.hlsl"

            struct v2fDN { float4 posCS : SV_POSITION; float3 normalWS : TEXCOORD0; };

            v2fDN vertDN(float3 posOS : POSITION, float3 normalOS : NORMAL)
            {
                v2fDN o;
                o.posCS    = TransformObjectToHClip(posOS);
                o.normalWS = TransformObjectToWorldNormal(normalOS);
                return o;
            }
            float4 fragDN(v2fDN i) : SV_Target
            {
                return float4(normalize(i.normalWS) * 0.5 + 0.5, 0);
            }
            ENDHLSL
        }
    }
}
