using UnityEngine;
#if UNITY_EDITOR
using UnityEditor;
#endif

// Mid_LanternGlow 복사 — interiorGlowRenderers 검색 셰이더를 CG/Final_SnowCover로 변경
[ExecuteAlways]
public class Final_LanternGlow : MonoBehaviour
{
    [Header("진폭·속도")]
    [Range(0f, 0.5f)] public float amplitude = 0.15f;
    public float speed = 0.8f;
    public float seed = 0f;

    [Header("기준 세기")]
    public float baseGlowIntensity       = 0.9f;
    public float baseInnerLight          = 1.0f;
    public float baseInteriorLight       = 5.0f;
    public float baseHanjiGlow           = 1.6f;
    public float baseInteriorGlowStrength = 1.0f;
    public float baseWindowSpot          = 10f;

    [Header("참조 (OnEnable에서 자동으로 채워짐)")]
    [SerializeField] Renderer lanternBody;
    [SerializeField] Light innerLight;
    [SerializeField] Light interiorLight;
    [SerializeField] Renderer[] hanjiRenderers;
    [SerializeField] Renderer[] interiorGlowRenderers;
    [SerializeField] Light[]    windowSpots;

    MaterialPropertyBlock _mpb;

    void OnEnable()
    {
        _mpb = new MaterialPropertyBlock();
        AutoFind();
    }

    void AutoFind()
    {
        var bodyGO = GameObject.Find("Cheongsachorong/Pivot/Body");
        if (bodyGO) lanternBody = bodyGO.GetComponent<Renderer>();

        var innerGO = GameObject.Find("Cheongsachorong/Pivot/Body/InnerLight");
        if (innerGO) innerLight = innerGO.GetComponent<Light>();

        var intGO = GameObject.Find("Mid_InteriorLight");
        if (intGO) interiorLight = intGO.GetComponent<Light>();

        var hanjiRoot = GameObject.Find("HanjiPanel");
        if (hanjiRoot) hanjiRenderers = hanjiRoot.GetComponentsInChildren<Renderer>();

        // Final_SnowCover 셰이더 + _UseInteriorGlow=1 인 렌더러 수집
        var allR = Object.FindObjectsByType<Renderer>(FindObjectsSortMode.None);
        var list = new System.Collections.Generic.List<Renderer>();
        foreach (var r in allR)
        {
            foreach (var mat in r.sharedMaterials)
            {
                if (mat != null && mat.shader != null
                    && mat.shader.name == "CG/Final_SnowCover"
                    && mat.HasProperty("_UseInteriorGlow")
                    && mat.GetFloat("_UseInteriorGlow") > 0.5f)
                {
                    list.Add(r);
                    break;
                }
            }
        }
        interiorGlowRenderers = list.ToArray();

        string[] spotNames = { "Mid_WindowSpot_Back", "Mid_WindowSpot_Right", "Mid_WindowSpot_Left" };
        var spots = new System.Collections.Generic.List<Light>();
        foreach (var n in spotNames)
        {
            var go = GameObject.Find(n);
            if (go) spots.Add(go.GetComponent<Light>());
        }
        windowSpots = spots.ToArray();
    }

    void Update()
    {
        if (_mpb == null) _mpb = new MaterialPropertyBlock();

#if UNITY_EDITOR
        float t = Application.isPlaying ? Time.time : (float)EditorApplication.timeSinceStartup;
#else
        float t = Time.time;
#endif
        float noise  = Mathf.PerlinNoise(t * speed, seed) * 2f - 1f;
        float factor = 1f + amplitude * noise;

        ApplyMPB(lanternBody, "_GlowIntensity", baseGlowIntensity * factor);
        ApplyMPBAll(hanjiRenderers, "_GlowIntensity", baseHanjiGlow * factor);
        ApplyMPBAll(interiorGlowRenderers, "_InteriorGlowStrength", baseInteriorGlowStrength * factor);

        if (innerLight)    innerLight.intensity   = baseInnerLight    * factor;
        if (interiorLight) interiorLight.intensity = baseInteriorLight * factor;
        if (windowSpots != null)
            foreach (var s in windowSpots) if (s) s.intensity = baseWindowSpot * factor;
    }

    void ApplyMPB(Renderer r, string prop, float value)
    {
        if (!r) return;
        r.GetPropertyBlock(_mpb);
        _mpb.SetFloat(prop, value);
        r.SetPropertyBlock(_mpb);
    }

    void ApplyMPBAll(Renderer[] rs, string prop, float value)
    {
        if (rs == null) return;
        foreach (var r in rs) ApplyMPB(r, prop, value);
    }
}
