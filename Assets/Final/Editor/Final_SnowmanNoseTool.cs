// Assets/Final/Editor/Final_SnowmanNoseTool.cs
// 눈사람 본체(ProBuilder 메시 하나)의 머리에서 당근 코를 면 밀어내기(Extrude)로 만드는 도구.
// 사용법: Final_SnowmanBody 선택 → ProBuilder 면 선택 모드 → 코 자리 면 1개 클릭
//        → 메뉴 Tools/Final/Extrude Snowman Nose
// 동작: 선택 면을 주변으로 growRings번 넓혀 한 덩어리로 묶고,
//        그룹 Extrude를 3번 하면서 매번 평균 법선 방향으로 밀고 중심 쪽으로 모아 원뿔을 만든다.
using System.Collections.Generic;
using System.Linq;
using UnityEditor;
using UnityEditor.ProBuilder;
using UnityEngine;
using UnityEngine.ProBuilder;
using UnityEngine.ProBuilder.MeshOperations;
using PBMath = UnityEngine.ProBuilder.Math;
using EditorUtility = UnityEditor.EditorUtility;

public static class Final_SnowmanNoseTool
{
    const int growRings = 1;                                  // 선택을 몇 바퀴 넓힐지 (밑동 굵기)
    static readonly float[] pushLen = { 0.05f, 0.06f, 0.07f }; // 단마다 밀어낼 길이 (m, 로컬)
    static readonly float[] shrink  = { 0.75f, 0.50f, 0.04f }; // 단마다 중심 쪽으로 모으는 비율
    const string NoseMatPath = "Assets/Final/Materials/Final_Mat_Carrot.mat";

    [MenuItem("Tools/Final/Extrude Snowman Nose")]
    static void ExtrudeNose()
    {
        var go = Selection.activeGameObject;
        var mesh = go ? go.GetComponent<ProBuilderMesh>() : null;
        if (mesh == null) { EditorUtility.DisplayDialog("코 만들기", "ProBuilder 메시(Final_SnowmanBody)를 선택하세요.", "확인"); return; }

        var picked = mesh.GetSelectedFaces();
        if (picked == null || picked.Length == 0) { EditorUtility.DisplayDialog("코 만들기", "ProBuilder 면 선택 모드에서 코 자리 면을 1개 이상 선택하세요.", "확인"); return; }

        Undo.RegisterCompleteObjectUndo(new Object[] { mesh, go.GetComponent<MeshRenderer>(), go.GetComponent<MeshFilter>() }, "Extrude Snowman Nose");

        // 1) 선택을 주변 면까지 넓혀 한 덩어리로
        var faces = new HashSet<Face>(picked);
        for (int i = 0; i < growRings; i++) faces.UnionWith(ElementSelection.GrowSelection(mesh, faces));
        var cap = faces.ToArray();

        // 2) 밀어낼 방향 = 선택 면 법선 평균 (처음 한 번만 계산해서 끝까지 같은 방향)
        Vector3 dir = Vector3.zero;
        foreach (var f in cap) dir += PBMath.Normal(mesh, f);
        dir = dir.normalized;

        var allNoseFaces = new List<Face>(cap);

        for (int step = 0; step < pushLen.Length; step++)
        {
            // 그룹 Extrude (거리 0) → 옆면이 생기고 cap은 그대로 맨 앞 면으로 남음
            var sides = mesh.Extrude(cap, ExtrudeMethod.FaceNormal, 0f);
            if (sides != null) allNoseFaces.AddRange(sides);

            // cap 정점 그룹(겹친 정점 묶음)별로 한 번씩만 옮기기
            var positions = mesh.positions;
            var groups = new List<int>();
            var visited = new HashSet<int>();
            foreach (var idx in cap.SelectMany(f => f.distinctIndexes))
            {
                if (visited.Contains(idx)) continue;
                foreach (var c in mesh.GetCoincidentVertices(new[] { idx })) visited.Add(c);
                groups.Add(idx);
            }
            Vector3 center = Vector3.zero;
            foreach (var g in groups) center += positions[g];
            center /= groups.Count;

            foreach (var g in groups)
            {
                Vector3 p = mesh.positions[g];
                Vector3 target = center + (p - center) * shrink[step] + dir * pushLen[step];
                mesh.TranslateVertices(new[] { g }, target - p);
            }
        }

        // 3) 코 면 전부(앞면 + 옆면) 당근 색, 스무딩 그룹은 몸통과 분리
        var mat = AssetDatabase.LoadAssetAtPath<Material>(NoseMatPath);
        if (mat != null) mesh.SetMaterial(allNoseFaces, mat);
        foreach (var f in allNoseFaces) f.smoothingGroup = 2;

        mesh.ToMesh();
        mesh.Refresh();
        mesh.Optimize();
        mesh.SetSelectedFaces(cap);
        ProBuilderEditor.Refresh();
        EditorUtility.SetDirty(mesh);
        UnityEditor.SceneManagement.EditorSceneManager.MarkSceneDirty(go.scene);
        Debug.Log($"[Final] 코 Extrude 완료: 밑동 면 {cap.Length}개, Extrude {pushLen.Length}회");
    }
}
