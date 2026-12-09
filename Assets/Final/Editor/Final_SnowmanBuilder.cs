// Assets/Final/Editor/Final_SnowmanBuilder.cs
// 바탕: ProBuilder ShapeGenerator.GenerateIcosahedron / GenerateCone / GenerateCylinder
//       ExtrudeElements 없음 — 형태는 별도 오브젝트로 구성
// 바꾼 계산:
//   - positions y 압축(SquishY) + 아래 20% 소프트 압축(SoftFlattenBottom, y'=h-(h-y)*0.2) → 둥근 바닥
//   - 코 = GenerateCone, 밑면이 머리에 묻히도록 중심 위치 계산, 5° 아래 기울임
//   - 팔 = GenerateCylinder, 가운데 링을 InverseTransformDirection(down)으로 휘어서 나뭇가지 느낌
//   - 잔가지 = 70% 지점에서 35° 위쪽 방향으로 뻗는 짧은 Cylinder
//   - 모든 구체·원뿔 smoothingGroup=1 → 부드러운 법선

using System.Collections.Generic;
using System.Linq;
using UnityEditor;
using UnityEngine;
using UnityEngine.ProBuilder;
using UnityEngine.ProBuilder.MeshOperations;

public static class Final_SnowmanBuilder
{
    // 전체 높이 ~1.3m (R=0.55 → body h=0.825, head h=0.561, overlap 0.099 → 합 1.287)
    const float R     = 0.55f;
    const float HeadR = R * 0.6f;   // 0.33

    [MenuItem("Tools/Final/Build Snowman")]
    public static void Build()
    {
        var old = GameObject.Find("Final_Snowman");
        if (old != null) Object.DestroyImmediate(old);

        var root = new GameObject("Final_Snowman");
        root.transform.position = new Vector3(2.5f, 0f, 3.5f); // 임시 — 위치 확인 후 조정
        Undo.RegisterCreatedObjectUndo(root, "Build Final Snowman");

        // ── Body ──────────────────────────────────────────────────────────
        const float bodySqY = 0.75f;

        var body = ShapeGenerator.GenerateIcosahedron(PivotLocation.Center, R, 4, true, false);
        Undo.RegisterCreatedObjectUndo(body.gameObject, "Create Body");
        body.gameObject.name = "Body";
        body.transform.SetParent(root.transform, true);
        SquishY(body, bodySqY);
        SoftFlattenBottom(body); // 클램프 없이 y' = h - (h-y)*0.2 로 둥근 바닥 유지

        // 소프트 압축 후 실제 경계 계산 → body 위치·파생값 갱신
        float bodyBotLocal = body.positions.Min(p => p.y); // ≈ -0.28
        float bodyTopLocal = body.positions.Max(p => p.y); // = +0.4125 (상단 미변경)
        body.transform.localPosition = new Vector3(0f, -bodyBotLocal, 0f); // 바닥 root y=0
        float bodyMidY   = body.transform.localPosition.y;        // 적도(가장 넓은 부분) root y
        float bodyTopRoot = bodyMidY + bodyTopLocal;               // 몸통 꼭대기 root y

        ApplySmoothingExcludeBottom(body, 0.35f); // 아래 방향 법선 면 → 그룹 없음

        // ── Head ──────────────────────────────────────────────────────────
        const float headSqY   = 0.85f;
        float headHalfH  = HeadR * headSqY;                             // 0.2805
        float headLocalY = bodyTopRoot + headHalfH - HeadR * 0.3f;     // 실제 체인 값

        var head = ShapeGenerator.GenerateIcosahedron(PivotLocation.Center, HeadR, 4, true, false);
        Undo.RegisterCreatedObjectUndo(head.gameObject, "Create Head");
        head.gameObject.name = "Head";
        head.transform.SetParent(root.transform, true);
        head.transform.localPosition = new Vector3(0f, headLocalY, 0f);
        SquishY(head, headSqY);
        ApplySmoothingExcludeBottom(head, 0.35f);

        // ── 머티리얼 ──────────────────────────────────────────────────────
        EnsureFolder("Assets/Final/Materials");
        var snowMat = AssetDatabase.LoadAssetAtPath<Material>("Assets/Final/Materials/Final_Mat_SnowGlitter.mat")
                   ?? GetOrCreateMat("Final_Mat_SnowBody", new Color32(218, 228, 242, 255), 0.12f);
        var carrotMat = GetOrCreateMat("Final_Mat_Carrot",   new Color32(160,  90,  53, 255), 0.05f);
        var darkMat   = GetOrCreateMat("Final_Mat_Dark",     new Color32( 19,  28,  48, 255), 0.30f);
        var branchMat = GetOrCreateMat("Final_Mat_Branch",   new Color32( 28,  42,  69, 255), 0.05f);

        body.GetComponent<MeshRenderer>().sharedMaterial = snowMat;
        head.GetComponent<MeshRenderer>().sharedMaterial = snowMat;

        // ── 원뿔 당근 코 ──────────────────────────────────────────────────
        CreateConeNose(root.transform, headLocalY, carrotMat);

        // ── 석탄 눈 (머리 정면 좌우 대칭) ────────────────────────────────
        PlaceCoalSphere(root.transform, head, new Vector3( 0.45f, 0.38f, 0.80f).normalized, darkMat, "Eye_L", 0.030f);
        PlaceCoalSphere(root.transform, head, new Vector3(-0.45f, 0.38f, 0.80f).normalized, darkMat, "Eye_R", 0.030f);

        // ── 석탄 단추 (몸통 정면 세로, 위 25%~아래 30% 구간 3등분) ────────
        float bFull = bodyTopRoot;              // 실제 몸통 높이(root 기준)
        float bTop  = bFull * 0.75f;
        float bBot  = bFull * 0.30f;
        float bStep = (bTop - bBot) * 0.5f;

        PlaceCoalSphere(root.transform, body, BodyFrontDir(body, bTop),         darkMat, "Button_0", 0.025f);
        PlaceCoalSphere(root.transform, body, BodyFrontDir(body, bTop - bStep), darkMat, "Button_1", 0.025f);
        PlaceCoalSphere(root.transform, body, BodyFrontDir(body, bBot),         darkMat, "Button_2", 0.025f);

        // ── 나뭇가지 팔 ──────────────────────────────────────────────────
        CreateArmSet(root.transform, +1f, bodyMidY, branchMat);
        CreateArmSet(root.transform, -1f, bodyMidY, branchMat);

        // ── 프리팹 ───────────────────────────────────────────────────────
        EnsureFolder("Assets/Final/Prefabs");
        AssetDatabase.SaveAssets();
        AssetDatabase.Refresh();
        PrefabUtility.SaveAsPrefabAssetAndConnect(root, "Assets/Final/Prefabs/Final_Snowman.prefab",
            InteractionMode.AutomatedAction);

        // 전체 0.04m 내려서 바닥이 눈에 살짝 묻히게
        root.transform.position -= new Vector3(0f, 0.04f, 0f);

        // 선택 해제 (Game 뷰 확인용)
        Selection.activeObject = null;
        Debug.Log("[Final] Snowman rebuilt (v4). 위치 임시 (2.5, 0, 3.5) → Game 뷰 확인 후 위치 알려주세요.");
    }

    // ── 메시 변형 ─────────────────────────────────────────────────────────

    static void SquishY(ProBuilderMesh pb, float yScale)
    {
        var pos = pb.positions.ToArray();
        for (int i = 0; i < pos.Length; i++)
            pos[i] = new Vector3(pos[i].x, pos[i].y * yScale, pos[i].z);
        pb.positions = pos;
        pb.ToMesh(); pb.Refresh();
    }

    // 아래 20% 정점을 y' = h - (h-y)*0.2 로 부드럽게 압축 (클램프 없음)
    static void SoftFlattenBottom(ProBuilderMesh pb)
    {
        var pos    = pb.positions.ToArray();
        float yMin = pos.Min(p => p.y);
        float yMax = pos.Max(p => p.y);
        float h    = yMin + (yMax - yMin) * 0.20f; // 아래 20% 기준선
        for (int i = 0; i < pos.Length; i++)
            if (pos[i].y < h)
                pos[i] = new Vector3(pos[i].x, h - (h - pos[i].y) * 0.2f, pos[i].z);
        pb.positions = pos;
        pb.ToMesh(); pb.Refresh();
    }

    static void ApplySmoothing(ProBuilderMesh pb)
    {
        foreach (var f in pb.faces) f.smoothingGroup = 1;
        pb.ToMesh(); pb.Refresh();
    }

    // 전체 smoothing group 1, 단 아래 방향 법선이 큰 면은 group 0 (날카로운 바닥 경계)
    static void ApplySmoothingExcludeBottom(ProBuilderMesh pb, float downThreshold)
    {
        var pos = pb.positions;
        foreach (var f in pb.faces)
        {
            var ids = f.distinctIndexes;
            Vector3 n = Vector3.zero;
            if (ids.Count >= 3)
                n = Vector3.Cross(pos[ids[1]] - pos[ids[0]],
                                   pos[ids[2]] - pos[ids[0]]).normalized;
            f.smoothingGroup = Vector3.Dot(n, Vector3.down) > downThreshold ? 0 : 1;
        }
        pb.ToMesh(); pb.Refresh();
    }

    // ── 원뿔 당근 코 ──────────────────────────────────────────────────────

    static void CreateConeNose(Transform parent, float headLocalY, Material mat)
    {
        const float noselen  = 0.18f;   // 전체 길이
        const float noseRad  = 0.035f;  // 밑면 반지름
        const int   noseDiv  = 12;      // 옆면 분할
        const float embedDep = 0.02f;   // 머리 속으로 묻히는 깊이
        const float tiltDeg  = -5f;     // 아래 기울기

        // 코 방향 (5° 아래)
        Vector3 noseDir = new Vector3(0f, Mathf.Sin(tiltDeg * Mathf.Deg2Rad),
                                           Mathf.Cos(tiltDeg * Mathf.Deg2Rad));

        // 머리 정면 중앙 (눈보다 약간 아래, root 기준)
        Vector3 headFront = new Vector3(0f, headLocalY - 0.03f, HeadR);

        // 중심: base = headFront - embedDep*noseDir 이므로
        // center = base + noseDir * noselen/2 = headFront + noseDir*(noselen/2 - embedDep)
        Vector3 coneCenter = headFront + noseDir * (noselen * 0.5f - embedDep);

        var cone = ShapeGenerator.GenerateCone(PivotLocation.Center, noseRad, noselen, noseDiv);
        Undo.RegisterCreatedObjectUndo(cone.gameObject, "Create Nose");
        cone.gameObject.name   = "Nose";
        cone.transform.SetParent(parent, false);
        cone.transform.localPosition = coneCenter;
        cone.transform.rotation      = Quaternion.FromToRotation(Vector3.up, noseDir);
        cone.GetComponent<MeshRenderer>().sharedMaterial = mat;
        ApplySmoothing(cone);
    }

    // ── 석탄 구체: 별도 Icosahedron을 면 위에 반쯤 묻히게 배치 ──────────

    static void PlaceCoalSphere(Transform parent, ProBuilderMesh surface,
                                 Vector3 dir, Material mat, string objName, float radius)
    {
        // normalOffset = radius * 0.5f → 구 중심이 표면에서 반지름의 절반만큼 나와 절반 묻힘
        Vector3 worldPos = GetFaceWorldCenter(surface, dir, radius * 0.5f);

        var pb = ShapeGenerator.GenerateIcosahedron(PivotLocation.Center, radius, 1, true, false);
        Undo.RegisterCreatedObjectUndo(pb.gameObject, "Create " + objName);
        pb.gameObject.name = objName;
        pb.transform.SetParent(parent, false);
        pb.transform.position = worldPos;
        pb.GetComponent<MeshRenderer>().sharedMaterial = mat;
        pb.ToMesh(); pb.Refresh();
    }

    // 면 중심 + 법선 오프셋을 월드 좌표로 반환
    static Vector3 GetFaceWorldCenter(ProBuilderMesh pb, Vector3 dir, float normalOffset = 0f)
    {
        var face = FindFaceByNormal(pb, dir);
        if (face == null) return pb.transform.position;
        var pos = pb.positions;
        var ids = face.distinctIndexes;
        Vector3 c = Vector3.zero;
        foreach (int i in ids) c += pos[i];
        c /= ids.Count;
        Vector3 n = Vector3.Cross(pos[ids[1]] - pos[ids[0]],
                                   pos[ids[2]] - pos[ids[0]]).normalized;
        return pb.transform.TransformPoint(c) + pb.transform.TransformDirection(n) * normalOffset;
    }

    // 가장 dir 법선에 가까운 면 (excl 제외)
    static Face FindFaceByNormal(ProBuilderMesh pb, Vector3 dir,
                                  Face excl1 = null, Face excl2 = null)
    {
        Face best = null; float bestDot = -2f;
        var pos = pb.positions;
        foreach (var f in pb.faces)
        {
            if (f == excl1 || f == excl2) continue;
            var ids = f.distinctIndexes;
            if (ids.Count < 3) continue;
            Vector3 n = Vector3.Cross(pos[ids[1]] - pos[ids[0]],
                                      pos[ids[2]] - pos[ids[0]]).normalized;
            float d = Vector3.Dot(n, dir.normalized);
            if (d > bestDot) { bestDot = d; best = f; }
        }
        return best;
    }

    // root y 위치를 body 로컬 정면 방향 벡터로 변환
    static Vector3 BodyFrontDir(ProBuilderMesh body, float yInRoot)
    {
        float halfH      = body.transform.localPosition.y; // = R * bodySqY
        float bodyLocalY = yInRoot - halfH;
        float yNorm      = Mathf.Clamp(bodyLocalY / halfH, -0.99f, 0.99f);
        return new Vector3(0f, yNorm, 1f).normalized;
    }

    // ── 나뭇가지 팔 ───────────────────────────────────────────────────────

    static void CreateArmSet(Transform parent, float sign, float midBodyY, Material mat)
    {
        const float armLen     = 0.45f;
        const float armRad     = 0.015f;
        const float armAngle   = 25f;
        const float branchLen  = 0.12f;
        const float branchRad  = 0.012f;

        // 팔 방향: 옆으로(X) + 위쪽 25°
        Vector3 armDir = new Vector3(sign * Mathf.Cos(armAngle * Mathf.Deg2Rad),
                                      Mathf.Sin(armAngle * Mathf.Deg2Rad), 0f);

        // 시작점: 몸통 옆면에서 0.05m 꽂혀서 시작
        Vector3 bodyEdge  = new Vector3(sign * R, midBodyY, 0f);
        Vector3 armStart  = bodyEdge - armDir * 0.05f;
        Vector3 armCenter = armStart + armDir * (armLen * 0.5f);

        // 팔 Cylinder (반지름 0.015, 옆면 6, 높이 분할 3)
        var arm = ShapeGenerator.GenerateCylinder(PivotLocation.Center, 6, armRad, armLen, 3, 1);
        Undo.RegisterCreatedObjectUndo(arm.gameObject, "Create Arm");
        arm.gameObject.name = sign > 0f ? "Arm_L" : "Arm_R";
        arm.transform.SetParent(parent, false);
        arm.transform.localPosition = armCenter;
        arm.transform.rotation      = Quaternion.FromToRotation(Vector3.up, armDir);

        // 가운데 링(y≈0)을 아래 방향으로 약간 이동 → 나뭇가지처럼 살짝 처짐
        int[] midIds = VerticesAtLocalY(arm, 0f, 0.05f);
        if (midIds.Length > 0)
        {
            Vector3 localBend = arm.transform.InverseTransformDirection(Vector3.down * 0.025f);
            VertexPositioning.TranslateVertices(arm, midIds, localBend);
        }
        arm.GetComponent<MeshRenderer>().sharedMaterial = mat;
        arm.ToMesh(); arm.Refresh();

        // 잔가지: 70% 지점에서 (armAngle + 35°) 방향으로
        float branchTotal = armAngle + 35f;
        Vector3 branchDir = new Vector3(sign * Mathf.Cos(branchTotal * Mathf.Deg2Rad),
                                         Mathf.Sin(branchTotal * Mathf.Deg2Rad), 0f);
        Vector3 branchAttach = armStart + armDir * (armLen * 0.70f);
        Vector3 branchCenter = branchAttach + branchDir * (branchLen * 0.5f);

        var branch = ShapeGenerator.GenerateCylinder(PivotLocation.Center, 5, branchRad, branchLen, 1, 1);
        Undo.RegisterCreatedObjectUndo(branch.gameObject, "Create Branch");
        branch.gameObject.name = sign > 0f ? "Branch_L" : "Branch_R";
        branch.transform.SetParent(parent, false);
        branch.transform.localPosition = branchCenter;
        branch.transform.rotation      = Quaternion.FromToRotation(Vector3.up, branchDir);
        branch.GetComponent<MeshRenderer>().sharedMaterial = mat;
        branch.ToMesh(); branch.Refresh();
    }

    // 로컬 y ≈ targetY 인 정점 인덱스 반환
    static int[] VerticesAtLocalY(ProBuilderMesh pb, float targetY, float tolerance)
    {
        var pos  = pb.positions;
        var ids  = new List<int>();
        for (int i = 0; i < pos.Count; i++)
            if (Mathf.Abs(pos[i].y - targetY) < tolerance) ids.Add(i);
        return ids.ToArray();
    }

    // ── 에셋 유틸 ─────────────────────────────────────────────────────────

    static Material GetOrCreateMat(string name, Color32 color, float smoothness)
    {
        string path = "Assets/Final/Materials/" + name + ".mat";
        var mat = AssetDatabase.LoadAssetAtPath<Material>(path);
        if (mat == null)
        {
            mat = new Material(Shader.Find("Universal Render Pipeline/Lit")) { name = name };
            AssetDatabase.CreateAsset(mat, path);
        }
        mat.color = color;
        mat.SetFloat("_Smoothness", smoothness);
        return mat;
    }

    static void EnsureFolder(string path)
    {
        if (AssetDatabase.IsValidFolder(path)) return;
        var parts  = path.Split('/');
        string par = parts[0];
        for (int i = 1; i < parts.Length; i++)
        {
            string full = par + "/" + parts[i];
            if (!AssetDatabase.IsValidFolder(full))
                AssetDatabase.CreateFolder(par, parts[i]);
            par = full;
        }
    }
}
