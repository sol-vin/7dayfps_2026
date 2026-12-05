require "./solvin-trenchbroom"

@[Tool]
node SolvinTrenchbroomPlugin < EditorPlugin do
  def _enter_tree : Void
    Godot.print("[SolvinTrenchbroom] Addon activated.")
  end

  def _exit_tree : Void
  end
end
