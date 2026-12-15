extends SceneTree

func _initialize() -> void:
    var names = ["village_gate", "terracotta_roof", "bamboo_cluster", "rice_patch"]
    for name in names:
        var path = "res://" + name + ".glb"
        var model = load(path) as PackedScene
        if model == null:
            push_error("Could not import " + path)
            quit(1)
            return
        var node = model.instantiate()
        if node.find_children("*", "MeshInstance3D", true, false).is_empty():
            node.free()
            push_error("Imported scene contains no meshes: " + path)
            quit(1)
            return
        node.free()
        print("PASS ", path)
    quit(0)
