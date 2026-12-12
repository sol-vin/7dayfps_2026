# ==============================================================================
# RecipeFlowchartPanel — 2D Open-Canvas Potion Recipe Flowchart Editor (`Recipes` Tab)
# ==============================================================================
# - Reads all ingredients from `res://resources/master_ingredients.tres` and lists
#   them in a left-hand palette so clicking any ingredient drops a node onto the
#   2D `GraphEdit` drag field (or "Spawn All Ingredients" lays them all out).
# - Provides `+ MIX Node` with dynamically auto-growing input ports (`In 1`, `In 2`,
#   `In 3`, ...) and 1 `Result` output port, plus `+ EXPLODE Node` for explosive
#   reactions.
# - Persists the visual node layout & connections directly to
#   `res://resources/master_recipes.tres` (`RecipeBook`).

@[Tool]
node RecipeFlowchartPanel < Control do
  PORT_TYPE_FLOW    = 0_i64
  COLOR_PORT_IN     = Color.new(0.32_f32, 0.90_f32, 0.62_f32, 1.0_f32)
  COLOR_PORT_OUT    = Color.new(0.98_f32, 0.78_f32, 0.28_f32, 1.0_f32)
  COLOR_PORT_DANGER = Color.new(0.96_f32, 0.28_f32, 0.34_f32, 1.0_f32)

  signal item_selected_for_inspector(ingredient_id : String, definition : Godot::Resource)
  signal master_list_selected_for_inspector(master_list : Godot::Resource)

  @graph_edit : Godot::GraphEdit? = nil
  @palette_list_box : Godot::VBoxContainer? = nil
  @status_label : Godot::Label? = nil
  @active_book : RecipeBook? = nil
  @active_path : String = Alchemy::DEFAULT_RECIPES_PATH
  @spawn_stagger : Int32 = 0
  @rebuilding_ui : Bool = false
  property autosave_disabled : Bool = false

  getter last_inspected_ingredient_id : String = ""
  getter inspect_request_count : Int32 = 0
  @last_inspected_def : IngredientDef? = nil

  # Maps GraphNode child name -> metadata (`kind`, `ingredient_id`, `input_count`)
  @live_nodes : Hash(String, Alchemy::RecipeNodeSpec) = Hash(String, Alchemy::RecipeNodeSpec).new

  def last_inspected_definition : IngredientDef?
    @last_inspected_def
  end

  def graph_node_count : Int32
    @live_nodes.size
  end

  def graph_connection_count : Int32
    if (ge = @graph_edit) && !ge.pointer.null? && ge.alive?
      ge.get_connection_list.size.to_i32
    else
      0
    end
  end

  def node_spec_for(node_id : String) : Alchemy::RecipeNodeSpec?
    @live_nodes[node_id]?
  end

  def palette_icon_texture_for(ingredient_id : String) : Godot::Texture2D?
    box = @palette_list_box
    return nil unless box && !box.pointer.null? && box.alive?
    clean = ingredient_id.strip.downcase
    box.children.each do |row|
      next if row.pointer.null? || !row.alive?
      if (icon = row.get_node_or_null("PaletteIcon_#{clean}").try(&.godot_as?(Godot::TextureRect))) && icon.alive?
        tex = icon.get_texture
        return tex if !tex.pointer.null? && tex.alive?
      end
    end
    nil
  end

  def node_icon_texture_for(node_id : String) : Godot::Texture2D?
    ge = @graph_edit
    return nil unless ge && !ge.pointer.null? && ge.alive?
    if (gn = ge.get_node_or_null(node_id).try(&.godot_as?(Godot::GraphNode))) && gn.alive?
      (gn * "**").each do |ch|
        if ch.alive? && ch.get_name.to_s == "IngredientIcon"
          if tr = ch.godot_as?(Godot::TextureRect)
            tex = tr.get_texture
            return tex if !tex.pointer.null? && tex.alive?
          end
        end
      end
    end
    nil
  end

  def connect_ports_for_test!(from_node : String, from_port : Int32, to_node : String, to_port : Int32) : Void
    on_connection_request(from_node, from_port, to_node, to_port)
  end

  def spawn_ingredient_for_test!(ingredient_id : String) : String
    nid = allocate_id("ing_#{ingredient_id}")
    spec = Alchemy::RecipeNodeSpec.new(nid, "ingredient", ingredient_id, next_canvas_spawn_pos, 1)
    create_graph_node_widget!(spec)
    save_to_resource
    nid
  end

  def select_and_delete_node_for_test!(node_id : String) : Void
    if (ge = @graph_edit) && !ge.pointer.null? && ge.alive?
      if (gn = ge.get_node_or_null(node_id).try(&.godot_as?(Godot::GraphNode))) && gn.alive?
        gn.set_selected(true)
        delete_selected_nodes!
      end
    end
  end

  def click_palette_item_for_test!(ingredient_id : String) : Bool
    box = @palette_list_box
    return false unless box && !box.pointer.null? && box.alive?
    clean = Alchemy.normalize_ingredient_id(ingredient_id)
    box.children.each do |row|
      next if row.pointer.null? || !row.alive?
      if (btn = row.get_node_or_null("PaletteInspect_#{clean}").try(&.godot_as?(Godot::Button))) && btn.alive?
        btn.emit_signal("pressed")
        return true
      end
    end
    false
  end

  def click_graph_node_for_test!(node_id : String) : Bool
    ge = @graph_edit
    return false unless ge && !ge.pointer.null? && ge.alive?
    if (gn = ge.get_node_or_null(node_id).try(&.godot_as?(Godot::GraphNode))) && gn.alive?
      gn.set_selected(true)
      ge.emit_signal("node_selected", gn)
      return true
    end
    false
  end

  # Resolves the `PotionDef` or `IngredientDef` sub-resource inside `master_ingredients.tres`
  # and requests the Godot Inspector dock to inspect it while keeping the Recipes screen open.
  def inspect_ingredient_id!(ingredient_id : String) : IngredientDef?
    clean = Alchemy.normalize_ingredient_id(ingredient_id)
    return nil if clean.empty?
    master = IngredientList.load_master(reload: false)
    ing_def = master.find(clean)
    return nil unless ing_def

    @last_inspected_ingredient_id = ing_def.normalized_id
    @last_inspected_def = ing_def
    @inspect_request_count += 1
    kind_label = ing_def.potion? ? "PotionDef" : "IngredientDef"
    update_status_bar!("Inspecting #{kind_label}: #{ing_def.effective_display_name} (#{ing_def.normalized_id})")
    if !@pointer.null? && alive?
      emit(item_selected_for_inspector, ing_def.normalized_id, ing_def)
    end
    ing_def
  end

  def inspect_master_list! : IngredientList
    master = IngredientList.load_master(reload: false)
    update_status_bar!("Inspecting Master IngredientList (#{master.ingredients.size} items)")
    if !@pointer.null? && alive?
      emit(master_list_selected_for_inspector, master)
    end
    master
  end

  def on_graph_node_clicked!(node_id : String) : IngredientDef?
    spec = @live_nodes[node_id]?
    return nil unless spec && spec.kind == "ingredient"
    inspect_ingredient_id!(spec.ingredient_id)
  end

  def highlight_nodes_for_ingredient!(ingredient_id : String) : Int32
    ge = @graph_edit
    return 0 unless ge && !ge.pointer.null? && ge.alive?
    clean = Alchemy.normalize_ingredient_id(ingredient_id)
    matched = 0
    @rebuilding_ui = true
    begin
      ge.children.each do |ch|
        if gn = ch.godot_as?(Godot::GraphNode)
          next unless gn.alive?
          nid = gn.get_name.to_s
          is_match = if spec = @live_nodes[nid]?
                       spec.kind == "ingredient" && spec.ingredient_id == clean
                     else
                       false
                     end
          gn.set_selected(is_match)
          matched += 1 if is_match
        end
      end
    ensure
      @rebuilding_ui = false
    end
    matched
  end

  def save_master_ingredients!(master : IngredientList = IngredientList.load_master(reload: false)) : Bool
    return true if @autosave_disabled
    if Godot::Bridge.init_done? && !master.pointer.null? && master.alive?
      err = Godot::ResourceSaver.save(master, Alchemy::DEFAULT_INGREDIENTS_PATH)
      return err == Godot::Error::Ok
    end
    false
  end

  # Invoked by `addons/potion_recipes/plugin.gd` whenever an `IngredientDef`, `PotionDef`,
  # or `IngredientList` property is edited in the Godot Inspector dock.
  def on_inspected_definition_edited : Void
    master = IngredientList.load_master(reload: false)
    id_renamed = false
    if (inspected = @last_inspected_def) && !@last_inspected_ingredient_id.empty?
      new_id = inspected.normalized_id
      if !new_id.empty? && new_id != @last_inspected_ingredient_id
        clash = master.ingredients.any? { |other| !other.same?(inspected) && other.normalized_id == new_id }
        unless clash
          old_id = @last_inspected_ingredient_id
          @live_nodes.each do |nid, nspec|
            if nspec.kind == "ingredient" && nspec.ingredient_id == old_id
              @live_nodes[nid] = Alchemy::RecipeNodeSpec.new(nspec.id, nspec.kind, new_id, nspec.position, nspec.input_count)
              id_renamed = true
            end
          end
          @last_inspected_ingredient_id = new_id
        end
      end
    end

    save_master_ingredients!(master)
    refresh_ingredient_palette!(reload_disk: false)
    refresh_ingredient_node_titles!(reload_disk: false)
    save_to_resource if id_renamed
  end

  def _ready : Void
    set_anchors_preset(Godot::Control::LayoutPreset::PresetFullRect)
    set_h_size_flags(Godot::Control::SizeFlags::SizeExpandFill)
    set_v_size_flags(Godot::Control::SizeFlags::SizeExpandFill)

    build_ui!
    reload_from_disk!
  end

  def on_panel_shown : Void
    refresh_ingredient_palette!(reload_disk: false)
    refresh_ingredient_node_titles!(reload_disk: false)
  end

  def load_recipe_book_resource(res : Godot::Resource?) : Void
    return if res.nil? || res.not_nil!.pointer.null?
    r = res.not_nil!
    rpath = r.get_path
    @active_path = rpath.empty? ? Alchemy::DEFAULT_RECIPES_PATH : rpath
    if typed = Godot::Bridge.find_alive_instance(r.pointer).as?(RecipeBook)
      @active_book = typed
      typed.ensure_defaults_if_empty!
      populate_graph_from_book!(typed)
    else
      reload_from_disk!
    end
  end

  def save_to_resource : Bool
    book = sync_graph_into_book!
    return false unless book
    return true if @autosave_disabled
    save_master_ingredients! unless @last_inspected_def.nil?
    target_path = @active_path.empty? ? Alchemy::DEFAULT_RECIPES_PATH : @active_path

    if Godot::Bridge.init_done? && !book.pointer.null?
      err = Godot::ResourceSaver.save(book, target_path)
      if err == Godot::Error::Ok
        RecipeBook.load_master(reload: true)
        update_status_bar!("Saved -> #{target_path}")
        return true
      else
        update_status_bar!("Save failed (error #{err}) for #{target_path}")
        return false
      end
    end
    true
  end

  private def build_ui! : Void
    root_vbox = Godot.create(Godot::VBoxContainer)
    root_vbox.set_anchors_preset(Godot::Control::LayoutPreset::PresetFullRect)
    root_vbox.set_h_size_flags(Godot::Control::SizeFlags::SizeExpandFill)
    root_vbox.set_v_size_flags(Godot::Control::SizeFlags::SizeExpandFill)
    add_child(root_vbox)

    # --- Top Toolbar ---
    toolbar = Godot.create(Godot::HBoxContainer)
    toolbar.call("add_theme_constant_override", "separation", 8_i64)
    root_vbox.add_child(toolbar)

    title_lbl = Godot.create(Godot::Label)
    title_lbl.set_text("  Potion Recipe Flowchart  ")
    toolbar.add_child(title_lbl)

    add_mix_btn = Godot.create(Godot::Button)
    add_mix_btn.set_text("+ MIX Node")
    add_mix_btn.connect("pressed") { |_args| spawn_mix_node_at_view! }
    toolbar.add_child(add_mix_btn)

    add_exp_btn = Godot.create(Godot::Button)
    add_exp_btn.set_text("+ EXPLODE Node")
    add_exp_btn.connect("pressed") { |_args| spawn_explode_node_at_view! }
    toolbar.add_child(add_exp_btn)

    spawn_all_btn = Godot.create(Godot::Button)
    spawn_all_btn.set_text("Spawn All Ingredients")
    spawn_all_btn.connect("pressed") { |_args| spawn_all_ingredients_column! }
    toolbar.add_child(spawn_all_btn)

    inspect_list_btn = Godot.create(Godot::Button)
    inspect_list_btn.set_text("Inspect Master List")
    inspect_list_btn.connect("pressed") { |_args| inspect_master_list! }
    toolbar.add_child(inspect_list_btn)

    refresh_btn = Godot.create(Godot::Button)
    refresh_btn.set_text("Refresh Master List")
    refresh_btn.connect("pressed") do |_args|
      @last_inspected_def = nil
      refresh_ingredient_palette!(reload_disk: true)
      refresh_ingredient_node_titles!(reload_disk: true)
      update_status_bar!("Reloaded master_ingredients.tres")
    end
    toolbar.add_child(refresh_btn)

    del_btn = Godot.create(Godot::Button)
    del_btn.set_text("Delete Selected")
    del_btn.connect("pressed") { |_args| delete_selected_nodes! }
    toolbar.add_child(del_btn)

    save_btn = Godot.create(Godot::Button)
    save_btn.set_text("Save Recipes")
    save_btn.connect("pressed") { |_args| save_to_resource }
    toolbar.add_child(save_btn)

    # --- Main Split: Left Ingredient Palette | Right 2D GraphEdit Drag Field ---
    split = Godot.create(Godot::HSplitContainer)
    split.set_h_size_flags(Godot::Control::SizeFlags::SizeExpandFill)
    split.set_v_size_flags(Godot::Control::SizeFlags::SizeExpandFill)
    split.call("set_split_offset", 240_i64)
    root_vbox.add_child(split)

    left_panel = Godot.create(Godot::VBoxContainer)
    left_panel.set_custom_minimum_size(Vector2.new(220.0_f32, 0.0_f32))
    left_panel.set_v_size_flags(Godot::Control::SizeFlags::SizeExpandFill)
    split.add_child(left_panel)

    pal_header = Godot.create(Godot::Label)
    pal_header.set_text("Items (Click to Edit · + to Add):")
    left_panel.add_child(pal_header)

    scroll = Godot.create(Godot::ScrollContainer)
    scroll.set_h_size_flags(Godot::Control::SizeFlags::SizeExpandFill)
    scroll.set_v_size_flags(Godot::Control::SizeFlags::SizeExpandFill)
    left_panel.add_child(scroll)

    pal_box = Godot.create(Godot::VBoxContainer)
    pal_box.set_h_size_flags(Godot::Control::SizeFlags::SizeExpandFill)
    pal_box.call("add_theme_constant_override", "separation", 4_i64)
    scroll.add_child(pal_box)
    @palette_list_box = pal_box

    ge = Godot.create(Godot::GraphEdit)
    ge.set_name("RecipeGraphEdit")
    ge.set_h_size_flags(Godot::Control::SizeFlags::SizeExpandFill)
    ge.set_v_size_flags(Godot::Control::SizeFlags::SizeExpandFill)
    ge.call("set_right_disconnects", true)

    ge.connect("connection_request") do |args|
      if args.size >= 4
        fn = args[0].as_s rescue ""
        fp = args[1].as_i64.to_i32 rescue 0
        tn = args[2].as_s rescue ""
        tp = args[3].as_i64.to_i32 rescue 0
        on_connection_request(fn, fp, tn, tp)
      end
    end

    ge.connect("disconnection_request") do |args|
      if args.size >= 4
        fn = args[0].as_s rescue ""
        fp = args[1].as_i64.to_i32 rescue 0
        tn = args[2].as_s rescue ""
        tp = args[3].as_i64.to_i32 rescue 0
        on_disconnection_request(fn, fp, tn, tp)
      end
    end

    ge.connect("delete_nodes_request") do |_args|
      delete_selected_nodes!
    end

    ge.connect("end_node_move") do |_args|
      save_to_resource unless @rebuilding_ui
    end

    ge.connect("node_selected") do |args|
      if args.size >= 1 && !@rebuilding_ui
        if (n = args[0].as_node) && !n.pointer.null? && n.alive?
          on_graph_node_clicked!(n.get_name.to_s)
        end
      end
    end

    split.add_child(ge)
    @graph_edit = ge

    # --- Bottom Status Bar ---
    status = Godot.create(Godot::Label)
    status.set_text("Ready.")
    root_vbox.add_child(status)
    @status_label = status

    refresh_ingredient_palette!(reload_disk: true)
  end

  private def refresh_ingredient_palette!(reload_disk : Bool = false) : Void
    box = @palette_list_box
    return unless box && !box.pointer.null? && box.alive?

    box.children.dup.each do |ch|
      if !ch.pointer.null? && ch.alive?
        box.remove_child(ch)
        ch.queue_free
      end
    end

    master = IngredientList.load_master(reload: reload_disk)
    master.ingredients.each do |ing|
      nid = ing.normalized_id
      next if nid.empty?

      row = Godot.create(Godot::HBoxContainer)
      row.set_h_size_flags(Godot::Control::SizeFlags::SizeExpandFill)
      row.call("add_theme_constant_override", "separation", 4_i64)
      captured_id = nid

      if tex = ing.effective_icon_texture
        icon_rect = Godot.create(Godot::TextureRect)
        icon_rect.set_name("PaletteIcon_#{nid}")
        icon_rect.set_custom_minimum_size(Vector2.new(28.0_f32, 28.0_f32))
        icon_rect.call("set_expand_mode", 1_i64)
        icon_rect.call("set_stretch_mode", 5_i64)
        icon_rect.call("set_texture_filter", 1_i64)
        icon_rect.set_texture(tex)
        icon_rect.connect("gui_input") do |args|
          if args.size >= 1
            if (obj = args[0].as_obj) && !obj.pointer.null?
              if mb = Godot::InputEvent.wrap(obj.pointer).as?(Godot::InputEventMouseButton)
                if mb.is_pressed && mb.get_button_index.value == 1_i64
                  highlight_nodes_for_ingredient!(captured_id)
                  inspect_ingredient_id!(captured_id)
                end
              end
            end
          end
        end
        row.add_child(icon_rect)
      else
        swatch = Godot.create(Godot::ColorRect)
        swatch.set_custom_minimum_size(Vector2.new(18.0_f32, 18.0_f32))
        swatch.set_color(ing.color)
        row.add_child(swatch)
      end

      inspect_btn = Godot.create(Godot::Button)
      inspect_btn.set_name("PaletteInspect_#{nid}")
      inspect_btn.set_h_size_flags(Godot::Control::SizeFlags::SizeExpandFill)
      inspect_btn.set_text(ing.effective_display_name)
      inspect_btn.call("set_text_alignment", 0_i64)
      inspect_btn.set_tooltip_text("Click to inspect & edit #{ing.potion? ? "PotionDef" : "IngredientDef"} (#{nid})")
      inspect_btn.connect("pressed") do |_args|
        highlight_nodes_for_ingredient!(captured_id)
        inspect_ingredient_id!(captured_id)
      end
      row.add_child(inspect_btn)

      spawn_btn = Godot.create(Godot::Button)
      spawn_btn.set_name("PaletteSpawn_#{nid}")
      spawn_btn.set_custom_minimum_size(Vector2.new(28.0_f32, 28.0_f32))
      spawn_btn.set_text("+")
      spawn_btn.set_tooltip_text("Add #{ing.effective_display_name} node to flowchart")
      spawn_btn.connect("pressed") do |_args|
        spawn_ingredient_node_at_view!(captured_id)
        inspect_ingredient_id!(captured_id)
      end
      row.add_child(spawn_btn)

      box.add_child(row)
    end
  end

  private def reload_from_disk! : Void
    book = RecipeBook.load_master(reload: true)
    @active_book = book
    populate_graph_from_book!(book)
  end

  private def clear_graph_ui! : Void
    ge = @graph_edit
    return unless ge && !ge.pointer.null? && ge.alive?
    ge.clear_connections
    ge.children.dup.each do |ch|
      if gn = ch.godot_as?(Godot::GraphNode)
        if gn.alive?
          ge.remove_child(gn)
          gn.free
        end
      end
    end
    @live_nodes.clear
  end

  def populate_graph_from_book!(book : RecipeBook) : Void
    ge = @graph_edit
    return unless ge && !ge.pointer.null? && ge.alive?
    @rebuilding_ui = true
    clear_graph_ui!

    nodes = book.graph_nodes
    edges = book.graph_edges

    # Ensure each MIX node has enough input ports for its saved edges + 1 spare open port
    max_port_by_mix = Hash(String, Int32).new
    edges.each do |e|
      cur = max_port_by_mix[e.to_node]? || -1
      max_port_by_mix[e.to_node] = Math.max(cur, e.to_port)
    end

    nodes.each do |nspec|
      desired_inputs = nspec.input_count
      if nspec.kind == "mix"
        highest = max_port_by_mix[nspec.id]? || -1
        desired_inputs = Math.max(Math.max(desired_inputs, 2), highest + 2)
      end
      adjusted = Alchemy::RecipeNodeSpec.new(nspec.id, nspec.kind, nspec.ingredient_id, nspec.position, desired_inputs)
      create_graph_node_widget!(adjusted)
    end

    edges.each do |e|
      if @live_nodes.has_key?(e.from_node) && @live_nodes.has_key?(e.to_node)
        ge.connect_node(e.from_node, e.from_port.to_i64, e.to_node, e.to_port.to_i64)
      end
    end

    @rebuilding_ui = false
    book.compile_rules!
    update_status_bar!("Loaded #{nodes.size} nodes, #{edges.size} connections")
  end

  private def create_graph_node_widget!(spec : Alchemy::RecipeNodeSpec) : Godot::GraphNode?
    ge = @graph_edit
    return nil unless ge && !ge.pointer.null? && ge.alive?

    gn = Godot.create(Godot::GraphNode)
    gn.set_name(spec.id)
    gn.set_position_offset(spec.position)

    case spec.kind
    when "ingredient"
      ing_def = IngredientList.load_master.find(spec.ingredient_id)
      ing_spec = ing_def.try(&.to_spec) || IngredientList.load_master.find_spec(spec.ingredient_id)
      title = ing_spec ? ing_spec.display_name : spec.ingredient_id
      col = ing_spec ? ing_spec.color : Color.new(0.35_f32, 0.80_f32, 0.50_f32, 1.0_f32)

      gn.set_title(title)
      gn.set_custom_minimum_size(Vector2.new(180.0_f32, 72.0_f32))

      row = Godot.create(Godot::HBoxContainer)
      row.set_name("IngredientRow")
      row.set_mouse_filter(Godot::Control::MouseFilter::MouseFilterPass)
      resolved_icon_tex = ing_def.try(&.effective_icon_texture) ||
                          (ing_spec.try(&.flask_profile).try { |p| Alchemy::PotionFlasks.composite_icon_texture(p, col, ing_spec.not_nil!.flask_fill) }) ||
                          Alchemy.load_default_texture_for(spec.ingredient_id)
      if tex = resolved_icon_tex
        icon_rect = Godot.create(Godot::TextureRect)
        icon_rect.set_name("IngredientIcon")
        icon_rect.set_mouse_filter(Godot::Control::MouseFilter::MouseFilterPass)
        icon_rect.set_custom_minimum_size(Vector2.new(32.0_f32, 32.0_f32))
        icon_rect.call("set_expand_mode", 1_i64)
        icon_rect.call("set_stretch_mode", 5_i64)
        icon_rect.call("set_texture_filter", 1_i64)
        icon_rect.set_texture(tex)
        row.add_child(icon_rect)
      else
        swatch = Godot.create(Godot::ColorRect)
        swatch.set_name("IngredientSwatch")
        swatch.set_mouse_filter(Godot::Control::MouseFilter::MouseFilterPass)
        swatch.set_custom_minimum_size(Vector2.new(16.0_f32, 16.0_f32))
        swatch.set_color(col)
        row.add_child(swatch)
      end

      lbl = Godot.create(Godot::Label)
      lbl.set_name("IngredientIdLabel")
      lbl.set_mouse_filter(Godot::Control::MouseFilter::MouseFilterPass)
      lbl.set_h_size_flags(Godot::Control::SizeFlags::SizeExpandFill)
      lbl.set_text(" #{spec.ingredient_id} ")
      row.add_child(lbl)
      gn.add_child(row)

      # Left port 0 = result target from MIX; Right port 0 = ingredient source into MIX
      gn.set_slot(0_i64, true, PORT_TYPE_FLOW, COLOR_PORT_OUT, true, PORT_TYPE_FLOW, col)

      # Re-clicking an already-selected GraphNode also opens its PotionDef / IngredientDef in the Inspector
      captured_nid = spec.id
      gn.connect("gui_input") do |args|
        if args.size >= 1 && !@rebuilding_ui && gn.alive? && gn.is_selected
          if (obj = args[0].as_obj) && !obj.pointer.null?
            if mb = Godot::InputEvent.wrap(obj.pointer).as?(Godot::InputEventMouseButton)
              if mb.is_pressed && mb.get_button_index.value == 1_i64
                on_graph_node_clicked!(captured_nid)
              end
            end
          end
        end
      end
    when "mix"
      gn.set_title("MIX (Shake)")
      gn.set_custom_minimum_size(Vector2.new(175.0_f32, 84.0_f32))
      cnt = Math.max(spec.input_count, 2)
      spec.input_count = cnt
      cnt.times do |idx|
        append_mix_slot_row!(gn, idx)
      end
    when "explode"
      gn.set_title("💥 EXPLODE")
      gn.set_custom_minimum_size(Vector2.new(170.0_f32, 64.0_f32))
      lbl = Godot.create(Godot::Label)
      lbl.set_text("Orb Explosion Reaction")
      lbl.call("add_theme_color_override", "font_color", COLOR_PORT_DANGER)
      gn.add_child(lbl)
      gn.set_slot(0_i64, true, PORT_TYPE_FLOW, COLOR_PORT_DANGER, false, PORT_TYPE_FLOW, COLOR_PORT_DANGER)
    end

    ge.add_child(gn)
    @live_nodes[spec.id] = spec
    gn
  end

  private def append_mix_slot_row!(gn : Godot::GraphNode, slot_idx : Int32) : Void
    row_lbl = Godot.create(Godot::Label)
    row_lbl.set_name("MixSlot_#{slot_idx}")
    if slot_idx == 0
      row_lbl.set_text("In 1          Result ➔")
      gn.add_child(row_lbl)
      gn.set_slot(0_i64, true, PORT_TYPE_FLOW, COLOR_PORT_IN, true, PORT_TYPE_FLOW, COLOR_PORT_OUT)
    else
      row_lbl.set_text("In #{slot_idx + 1}")
      gn.add_child(row_lbl)
      gn.set_slot(slot_idx.to_i64, true, PORT_TYPE_FLOW, COLOR_PORT_IN, false, PORT_TYPE_FLOW, COLOR_PORT_OUT)
    end
  end

  # Dynamically grows or trims trailing empty input slots on a MIX node so there
  # is always an open `In N+1` port ready for additional ingredients!
  private def rebalance_mix_node_ports!(node_id : String) : Void
    ge = @graph_edit
    return unless ge && !ge.pointer.null? && ge.alive?
    spec = @live_nodes[node_id]?
    return unless spec && spec.kind == "mix"
    gn = ge.get_node_or_null(node_id).try(&.godot_as?(Godot::GraphNode))
    return unless gn && gn.alive?

    highest_connected = -1
    ge.get_connection_list.each do |conn|
      tn = conn.has_key?("to_node") ? (conn["to_node"].as_s rescue "") : ""
      if tn == node_id
        tp = conn.has_key?("to_port") ? (conn["to_port"].as_i64.to_i32 rescue 0) : 0
        highest_connected = Math.max(highest_connected, tp)
      end
    end

    desired_count = Math.max(2, highest_connected + 2)
    cur_count = spec.input_count

    if desired_count > cur_count
      (cur_count...desired_count).each do |idx|
        append_mix_slot_row!(gn, idx)
      end
      spec.input_count = desired_count
      @live_nodes[node_id] = spec
    elsif desired_count < cur_count
      ((desired_count)...cur_count).reverse_each do |idx|
        gn.clear_slot(idx.to_i64)
        if (row = gn.get_node_or_null("MixSlot_#{idx}")) && !row.pointer.null? && row.alive?
          gn.remove_child(row)
          row.free
        end
      end
      spec.input_count = desired_count
      @live_nodes[node_id] = spec
      gn.call("reset_size")
    end
  end

  private def on_connection_request(from_node : String, from_port : Int32, to_node : String, to_port : Int32) : Void
    return if from_node.empty? || to_node.empty? || from_node == to_node
    ge = @graph_edit
    return unless ge && !ge.pointer.null? && ge.alive?

    src_spec = @live_nodes[from_node]?
    dst_spec = @live_nodes[to_node]?
    return unless src_spec && dst_spec

    # Prevent nonsensical Ingredient -> Ingredient or Ingredient -> EXPLODE direct wires (must go through MIX!)
    if src_spec.kind == "ingredient" && dst_spec.kind != "mix"
      update_status_bar!("Connect ingredients into a MIX node first!")
      return
    end

    # Replace any existing incoming wire on `(to_node, to_port)` and ensure MIX output has 1 result target
    ge.get_connection_list.each do |conn|
      cfn = conn.has_key?("from_node") ? (conn["from_node"].as_s rescue "") : ""
      cfp = conn.has_key?("from_port") ? (conn["from_port"].as_i64.to_i32 rescue 0) : 0
      ctn = conn.has_key?("to_node") ? (conn["to_node"].as_s rescue "") : ""
      ctp = conn.has_key?("to_port") ? (conn["to_port"].as_i64.to_i32 rescue 0) : 0

      if ctn == to_node && ctp == to_port
        ge.disconnect_node(cfn, cfp.to_i64, ctn, ctp.to_i64)
      elsif src_spec.kind == "mix" && cfn == from_node && cfp == from_port
        ge.disconnect_node(cfn, cfp.to_i64, ctn, ctp.to_i64)
      end
    end

    ge.connect_node(from_node, from_port.to_i64, to_node, to_port.to_i64)
    rebalance_mix_node_ports!(to_node) if dst_spec.kind == "mix"
    save_to_resource
  end

  private def on_disconnection_request(from_node : String, from_port : Int32, to_node : String, to_port : Int32) : Void
    ge = @graph_edit
    return unless ge && !ge.pointer.null? && ge.alive?
    ge.disconnect_node(from_node, from_port.to_i64, to_node, to_port.to_i64)
    if (dst_spec = @live_nodes[to_node]?) && dst_spec.kind == "mix"
      rebalance_mix_node_ports!(to_node)
    end
    save_to_resource
  end

  private def next_canvas_spawn_pos : Vector2
    ge = @graph_edit
    base = Vector2.new(220.0_f32, 140.0_f32)
    if ge && !ge.pointer.null? && ge.alive?
      scroll = ge.get_scroll_offset
      zoom = ge.get_zoom.to_f32.clamp(0.25_f32, 4.0_f32)
      sz = ge.get_size
      center = (scroll + Vector2.new(Math.max(sz.x, 400.0_f32) * 0.38_f32, Math.max(sz.y, 300.0_f32) * 0.35_f32)) / zoom
      base = center
    end
    offset_step = (@spawn_stagger % 7).to_f32 * 26.0_f32
    @spawn_stagger += 1
    Vector2.new(base.x + offset_step, base.y + offset_step)
  end

  private def allocate_id(prefix : String) : String
    book = @active_book || RecipeBook.load_master
    id = book.allocate_node_id(prefix)
    while @live_nodes.has_key?(id)
      id = book.allocate_node_id(prefix)
    end
    id
  end

  private def spawn_ingredient_node_at_view!(ingredient_id : String) : Void
    nid = allocate_id("ing_#{ingredient_id}")
    spec = Alchemy::RecipeNodeSpec.new(nid, "ingredient", ingredient_id, next_canvas_spawn_pos, 1)
    create_graph_node_widget!(spec)
    save_to_resource
  end

  private def spawn_mix_node_at_view! : Void
    nid = allocate_id("mix")
    spec = Alchemy::RecipeNodeSpec.new(nid, "mix", "", next_canvas_spawn_pos, 2)
    create_graph_node_widget!(spec)
    save_to_resource
  end

  private def spawn_explode_node_at_view! : Void
    nid = allocate_id("explode")
    spec = Alchemy::RecipeNodeSpec.new(nid, "explode", "", next_canvas_spawn_pos, 1)
    create_graph_node_widget!(spec)
    save_to_resource
  end

  private def spawn_all_ingredients_column! : Void
    master = IngredientList.load_master(reload: true)
    start_pos = next_canvas_spawn_pos
    y_cursor = start_pos.y
    master.ingredients.each do |ing|
      nid_slug = ing.normalized_id
      next if nid_slug.empty?
      node_id = allocate_id("ing_#{nid_slug}")
      spec = Alchemy::RecipeNodeSpec.new(node_id, "ingredient", nid_slug, Vector2.new(start_pos.x, y_cursor), 1)
      create_graph_node_widget!(spec)
      y_cursor += 105.0_f32
    end
    save_to_resource
  end

  private def delete_selected_nodes! : Void
    ge = @graph_edit
    return unless ge && !ge.pointer.null? && ge.alive?

    to_delete = Set(String).new
    ge.children.each do |ch|
      if gn = ch.godot_as?(Godot::GraphNode)
        if gn.alive? && gn.is_selected
          to_delete << gn.get_name.to_s
        end
      end
    end
    return if to_delete.empty?

    affected_mixes = Set(String).new
    ge.get_connection_list.each do |conn|
      fn = conn.has_key?("from_node") ? (conn["from_node"].as_s rescue "") : ""
      fp = conn.has_key?("from_port") ? (conn["from_port"].as_i64.to_i32 rescue 0) : 0
      tn = conn.has_key?("to_node") ? (conn["to_node"].as_s rescue "") : ""
      tp = conn.has_key?("to_port") ? (conn["to_port"].as_i64.to_i32 rescue 0) : 0
      if to_delete.includes?(fn) || to_delete.includes?(tn)
        ge.disconnect_node(fn, fp.to_i64, tn, tp.to_i64)
        affected_mixes << tn unless to_delete.includes?(tn)
      end
    end

    to_delete.each do |nid|
      @live_nodes.delete(nid)
      if (node = ge.get_node_or_null(nid)) && !node.pointer.null? && node.alive?
        ge.remove_child(node)
        node.free
      end
    end

    affected_mixes.each { |mid| rebalance_mix_node_ports!(mid) }
    save_to_resource
  end

  private def refresh_ingredient_node_titles!(reload_disk : Bool = false) : Void
    ge = @graph_edit
    return unless ge && !ge.pointer.null? && ge.alive?
    master = IngredientList.load_master(reload: reload_disk)
    @live_nodes.each do |nid, spec|
      next unless spec.kind == "ingredient"
      if (gn = ge.get_node_or_null(nid).try(&.godot_as?(Godot::GraphNode))) && gn.alive?
        ing_def = master.find(spec.ingredient_id)
        if ispec = (ing_def.try(&.to_spec) || master.find_spec(spec.ingredient_id))
          gn.set_title(ispec.display_name)
          gn.set_slot(0_i64, true, PORT_TYPE_FLOW, COLOR_PORT_OUT, true, PORT_TYPE_FLOW, ispec.color)
          if (row = gn.get_node_or_null("IngredientRow")) && row.alive?
            if (icon_tex = ing_def.try(&.effective_icon_texture))
              if (tr = row.get_node_or_null("IngredientIcon").try(&.godot_as?(Godot::TextureRect))) && tr.alive?
                tr.set_texture(icon_tex)
              end
            end
            if (id_lbl = row.get_node_or_null("IngredientIdLabel").try(&.godot_as?(Godot::Label))) && id_lbl.alive?
              id_lbl.set_text(" #{spec.ingredient_id} ")
            end
          end
        end
      end
    end
  end

  private def sync_graph_into_book! : RecipeBook?
    ge = @graph_edit
    return nil unless ge && !ge.pointer.null? && ge.alive?
    book = @active_book || RecipeBook.load_master

    nodes_out = [] of Alchemy::RecipeNodeSpec
    @live_nodes.each do |nid, spec|
      pos = spec.position
      if (gn = ge.get_node_or_null(nid).try(&.godot_as?(Godot::GraphNode))) && gn.alive?
        pos = gn.get_position_offset
      end
      updated = Alchemy::RecipeNodeSpec.new(nid, spec.kind, spec.ingredient_id, pos, spec.input_count)
      @live_nodes[nid] = updated
      nodes_out << updated
    end

    edges_out = [] of Alchemy::RecipeEdgeSpec
    ge.get_connection_list.each do |conn|
      fn = conn.has_key?("from_node") ? (conn["from_node"].as_s rescue "") : ""
      fp = conn.has_key?("from_port") ? (conn["from_port"].as_i64.to_i32 rescue 0) : 0
      tn = conn.has_key?("to_node") ? (conn["to_node"].as_s rescue "") : ""
      tp = conn.has_key?("to_port") ? (conn["to_port"].as_i64.to_i32 rescue 0) : 0
      next if fn.empty? || tn.empty?
      edges_out << Alchemy::RecipeEdgeSpec.new(fn, fp, tn, tp)
    end

    book.set_graph!(nodes_out, edges_out)
    @active_book = book
    book
  end

  private def update_status_bar!(prefix : String) : Void
    lbl = @status_label
    return unless lbl && !lbl.pointer.null? && lbl.alive?
    book = @active_book
    if b = book
      rules = b.compile_rules!
      exp_cnt = rules.values.count(&.explodes?)
      lbl.set_text("#{prefix}  |  #{rules.size} active MIX recipe(s) (#{exp_cnt} EXPLODE reaction(s))")
    else
      lbl.set_text(prefix)
    end
  end
end
