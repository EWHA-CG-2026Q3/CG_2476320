// Assets/Final/Scripts/Final_SnowBezierPatch.cs
// 쌍삼차 베지어(Bicubic Bezier) 눈 언덕 메시 생성기
//
// S23 쌍선형 패치(꼭짓점 4개 lerp) → 쌍삼차 베지어(제어점 16개, De Casteljau 2단계) + 해석적 법선
//
// P(u,v) 계산 (De Casteljau 2단계):
//   1단계) 각 u-열(ui=0..3)에 대해 v 방향 De Casteljau → Q[ui] = B(cp[ui,0..3], v)
//   2단계) Q[0..3]을 u 방향 De Casteljau → P(u,v) = B(Q[0..3], u)
//
// 해석적 법선:
//   dP/du = B'(Q[0..3], u),  dP/dv = B(dQ[0..3], u),  dQ[ui] = B'(cp[ui*], v)
//   normal = normalize(cross(dP/dv, dP/du))

using UnityEngine;
#if UNITY_EDITOR
using UnityEditor;
#endif

[ExecuteAlways]
[RequireComponent(typeof(MeshFilter), typeof(MeshRenderer))]
public class Final_SnowBezierPatch : MonoBehaviour
{
    [Header("제어점 (4x4, index = ui*4+vi)")]
    public Vector3[] controlPoints;

    [Header("Mesh")]
    [Range(4, 64)] public int resolution = 24;

    [Header("Randomization")]
    public int   seed      = 0;
    [Range(0f, 0.8f)]
    public float bumpiness = 0.3f;

    [Header("UV")]
    public float uvScale = 1.25f; // 바닥 텍스처 타일 1장의 월드 크기 (10m plane / _Tiling 8 = 1.25)

    [Header("Material")]
    public Material snowMaterial;

    MeshFilter   _mf;
    MeshRenderer _mr;

    void Reset()     { SetDefaultControlPoints(); }
    void OnEnable()  { if (controlPoints == null || controlPoints.Length != 16) SetDefaultControlPoints(); Rebuild(); }
    void OnValidate(){ if (controlPoints == null || controlPoints.Length != 16) SetDefaultControlPoints(); Rebuild(); }

    public void SetDefaultControlPoints()
    {
        controlPoints = new Vector3[16];
        float[] xs = { -3f, -1f, 1f, 3f };
        float[] zs = { -3f, -1f, 1f, 3f };
        // 가운데 4개 높이 2.0~2.8m (실제 꼭대기는 Bezier 특성상 이보다 낮게 나옴)
        float[,] ch = { { 2.4f, 2.8f }, { 2.0f, 2.6f } }; // [ui-1, vi-1]
        for (int ui = 0; ui < 4; ui++)
            for (int vi = 0; vi < 4; vi++)
            {
                bool inner = (ui == 1 || ui == 2) && (vi == 1 || vi == 2);
                float y = inner ? ch[ui - 1, vi - 1] : 0f;
                controlPoints[ui * 4 + vi] = new Vector3(xs[ui], y, zs[vi]);
            }
    }

    public void Rebuild()
    {
        if (_mf == null) _mf = GetComponent<MeshFilter>();
        if (_mr == null) _mr = GetComponent<MeshRenderer>();
        _mf.sharedMesh = BuildMesh();
        if (snowMaterial != null) _mr.sharedMaterial = snowMaterial;
    }

    // 가운데 4개 제어점 높이에 seed 기반 무작위 추가
    Vector3[] BumpedPoints()
    {
        var cp = (Vector3[])controlPoints.Clone();
        if (bumpiness <= 0f) return cp;
        var rng = new System.Random(seed);
        // (ui=1,vi=1)=5, (ui=1,vi=2)=6, (ui=2,vi=1)=9, (ui=2,vi=2)=10
        int[] center = { 5, 6, 9, 10 };
        foreach (int i in center)
        {
            float n = (float)(rng.NextDouble() * 2.0 - 1.0);
            cp[i].y += n * bumpiness;
        }
        return cp;
    }

    // ── Bezier helpers ─────────────────────────────────────────────────
    static Vector3 B(Vector3 p0, Vector3 p1, Vector3 p2, Vector3 p3, float t)
    {
        float u = 1f - t;
        return u*u*u*p0 + 3f*u*u*t*p1 + 3f*u*t*t*p2 + t*t*t*p3;
    }

    // B'(t) = 3 × 2차 베지어(차이 벡터)
    static Vector3 BD(Vector3 p0, Vector3 p1, Vector3 p2, Vector3 p3, float t)
    {
        float u = 1f - t;
        return 3f * (u*u*(p1-p0) + 2f*u*t*(p2-p1) + t*t*(p3-p2));
    }

    // u-열 ui에서 v 방향 Bezier 값과 도함수 동시 계산
    static void EvalRow(Vector3[] cp, int ui, float v, out Vector3 q, out Vector3 dq)
    {
        int b = ui * 4;
        q  = B (cp[b], cp[b+1], cp[b+2], cp[b+3], v);
        dq = BD(cp[b], cp[b+1], cp[b+2], cp[b+3], v);
    }

    static void Evaluate(Vector3[] cp, float u, float v,
                         out Vector3 pos, out Vector3 du, out Vector3 dv)
    {
        Vector3 q0, q1, q2, q3, dq0, dq1, dq2, dq3;
        EvalRow(cp, 0, v, out q0, out dq0);
        EvalRow(cp, 1, v, out q1, out dq1);
        EvalRow(cp, 2, v, out q2, out dq2);
        EvalRow(cp, 3, v, out q3, out dq3);
        pos = B (q0, q1, q2, q3, u);     // 위치
        du  = BD(q0, q1, q2, q3, u);     // dP/du
        dv  = B (dq0, dq1, dq2, dq3, u); // dP/dv (연쇄 법칙)
    }

    // ── Mesh 빌드 ──────────────────────────────────────────────────────
    Mesh BuildMesh()
    {
        Vector3[] cp = BumpedPoints();
        int N    = resolution;
        int vtxC = (N+1) * (N+1);
        var verts = new Vector3[vtxC];
        var norms = new Vector3[vtxC];
        var uvArr = new Vector2[vtxC];

        for (int j = 0; j <= N; j++)
        {
            float v = (float)j / N;
            for (int i = 0; i <= N; i++)
            {
                float u  = (float)i / N;
                int   vi = j*(N+1) + i;
                Vector3 pos, dU, dV;
                Evaluate(cp, u, v, out pos, out dU, out dV);
                Vector3 n = Vector3.Cross(dV, dU); // cross(dP/dv, dP/du) → 위쪽
                verts[vi] = pos;
                norms[vi] = n.sqrMagnitude < 1e-10f ? Vector3.up : n.normalized;
                float us = uvScale > 0f ? uvScale : 1f;
                uvArr[vi] = new Vector2(pos.x / us, pos.z / us);
            }
        }

        var tris = new int[N * N * 6];
        int ti = 0;
        for (int j = 0; j < N; j++)
            for (int i = 0; i < N; i++)
            {
                int a = j*(N+1)+i, b = a+1, c = a+(N+1), d = c+1;
                tris[ti++]=a; tris[ti++]=c; tris[ti++]=b;
                tris[ti++]=b; tris[ti++]=c; tris[ti++]=d;
            }

        var mesh = new Mesh { name = "Final_SnowBezierPatch" };
        mesh.vertices  = verts;
        mesh.normals   = norms;
        mesh.uv        = uvArr;
        mesh.triangles = tris;
        mesh.RecalculateTangents();
        mesh.RecalculateBounds();
        return mesh;
    }

    // ── Gizmos ─────────────────────────────────────────────────────────
#if UNITY_EDITOR
    void OnDrawGizmosSelected()
    {
        if (controlPoints == null || controlPoints.Length != 16) return;
        var cp = BumpedPoints();

        // 제어점 구
        Gizmos.color = Color.yellow;
        foreach (var p in cp)
            Gizmos.DrawSphere(transform.TransformPoint(p), 0.09f);

        // 제어망 선 (v 방향 / u 방향)
        Gizmos.color = new Color(0.4f, 0.8f, 1f, 0.7f);
        for (int ui = 0; ui < 4; ui++)
            for (int vi = 0; vi < 3; vi++)
                Gizmos.DrawLine(
                    transform.TransformPoint(cp[ui*4+vi]),
                    transform.TransformPoint(cp[ui*4+vi+1]));
        for (int vi = 0; vi < 4; vi++)
            for (int ui = 0; ui < 3; ui++)
                Gizmos.DrawLine(
                    transform.TransformPoint(cp[ui*4+vi]),
                    transform.TransformPoint(cp[(ui+1)*4+vi]));
    }

    [MenuItem("Tools/Final/Create Snow Hill")]
    static void CreateHill()
    {
        var go = new GameObject("Final_SnowHill");
        Undo.RegisterCreatedObjectUndo(go, "Create Snow Hill");
        go.AddComponent<MeshFilter>();
        go.AddComponent<MeshRenderer>();
        var patch = go.AddComponent<Final_SnowBezierPatch>();
        patch.SetDefaultControlPoints();
        var mat = AssetDatabase.LoadAssetAtPath<Material>(
            "Assets/Final/Materials/Final_Mat_SnowGlitter.mat");
        patch.snowMaterial = mat;
        patch.Rebuild();
        Selection.activeGameObject = go;
        Debug.Log("[Final] Snow Hill created. Inspector에서 seed/bumpiness로 모양 조정 가능.");
    }
#endif
}
