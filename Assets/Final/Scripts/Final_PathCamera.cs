// S22: 단일 대상 LookAt → 샷 지점 회전 사이 Slerp 보간 + 샷마다 정지
using Unity.Mathematics;
using UnityEngine;
using UnityEngine.InputSystem;
using UnityEngine.Splines;

public class Final_PathCamera : MonoBehaviour
{
    public SplineContainer path;
    public float duration = 50f;
    [Range(0.1f, 0.9f)] public float slowFactor = 0.3f;
    [Range(0.02f, 0.3f)] public float slowWindow = 0.1f;
    float _t;
    bool _playing = true;
    Transform[] _shots;

    void Start() => CacheShots();

    void CacheShots()
    {
        if (path == null) return;
        var list = new System.Collections.Generic.List<Transform>();
        foreach (Transform c in path.transform)
            if (c.name.StartsWith("CamShot_"))
                list.Add(c);
        list.Sort((a, b) => string.Compare(a.name, b.name, System.StringComparison.Ordinal));
        _shots = list.ToArray();
    }

    void Update()
    {
        if (Keyboard.current.pKey.wasPressedThisFrame) _playing = !_playing;
        if (Keyboard.current.rKey.wasPressedThisFrame) { _t = 0f; _playing = true; }

        if (!_playing || path == null || _shots == null || _shots.Length < 2) return;

        int n = _shots.Length; // Closed=true → n 세그먼트

        // 가장 가까운 Knot까지의 원형 거리로 속도 계산
        float minDist = float.MaxValue;
        for (int k = 0; k < n; k++)
        {
            float d = Mathf.Abs(_t - (float)k / n);
            d = Mathf.Min(d, 1f - d); // 원형 거리
            if (d < minDist) minDist = d;
        }
        float nearness = Smoothstep(1f - Mathf.Clamp01(minDist / slowWindow));
        float speedMult = Mathf.Lerp(1f, slowFactor, nearness);
        _t = Mathf.Repeat(_t + speedMult / duration * Time.deltaTime, 1f);

        // 위치
        float3 lp = path.Spline.EvaluatePosition(_t);
        transform.position = path.transform.TransformPoint(lp);

        // 회전: smoothstep(s)로 세그먼트 양끝에서 각속도를 0으로 수렴
        // → CamShot 지점에서 정확한 앵글 + 경계 부드럽게 연결
        int seg = (int)(_t * n) % n;
        float s = Smoothstep(_t * n - (int)(_t * n));
        transform.rotation = Quaternion.Slerp(_shots[seg].rotation, _shots[(seg + 1) % n].rotation, s);
    }

    static float Smoothstep(float t) { t = Mathf.Clamp01(t); return t * t * (3f - 2f * t); }
}
