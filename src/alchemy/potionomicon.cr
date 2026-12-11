# ==============================================================================
# Potionomicon — Discovery Journal, Editable Toast Popup, 3D World Book &
#                Bottom-25% Dual-Page Compendium with Deformable Page-Curl Mesh
# ==============================================================================

module Alchemy
  POTIONOMICON_TEX_PATH     = "res://textures/items/potionomicon.png"
  DISCOVERY_POPUP_SCENE     = "res://scenes/discovery_popup.tscn"
  PAGE_TURN_SHADER_PATH     = "res://shaders/page_turn.gdshader"

  # Tracks which `IngredientList` items the player has discovered (via picking up /
  # touching or brewing / mixing) and fires one-time discovery callbacks.
  class DiscoveryJournal
    alias Listener = IngredientSpec -> Nil

    @@active : DiscoveryJournal = DiscoveryJournal.new

    def self.active : DiscoveryJournal
      @@active
    end

    @discovered_ids : Set(String) = Set(String).new
    @keyed_listeners : Hash(UInt64, Listener) = Hash(UInt64, Listener).new
    @listeners : ::Array(Listener) = [] of Listener

    def discovered_ids : Set(String)
      @discovered_ids
    end

    def discovered_count : Int32
      @discovered_ids.size
    end

    def reset! : self
      @discovered_ids.clear
      self
    end

    def clear_listeners! : self
      @listeners.clear
      @keyed_listeners.clear
      self
    end

    def on_discovered(&block : IngredientSpec -> Nil) : Void
      @listeners << block
    end

    def add_listener(key : UInt64, &block : IngredientSpec -> Nil) : Void
      @keyed_listeners[key] = block
    end

    def remove_listener(key : UInt64) : Void
      @keyed_listeners.delete(key)
    end

    def discovered?(ingredient_id : String) : Bool
      clean = ingredient_id.strip.downcase
      return false if clean.empty?
      @discovered_ids.includes?(clean)
    end

    # Attempts to unlock `ingredient_id` against `list`.
    # Returns the newly unlocked `IngredientSpec` ONLY on the very first unlock;
    # returns `nil` if already discovered, anonymous (`__mix:...`), or unknown.
    def discover!(
      ingredient_id : String,
      list : IngredientList? = nil,
      notify : Bool = true,
    ) : IngredientSpec?
      clean = ingredient_id.strip.downcase
      return nil if clean.empty? || clean.starts_with?("__mix:")
      return nil if @discovered_ids.includes?(clean)

      resolved_list = list || IngredientList.load_master
      spec = resolved_list.find_spec(clean)
      return nil unless spec

      @discovered_ids << spec.id
      if notify
        @listeners.each { |cb| cb.call(spec) }
        @keyed_listeners.each_value { |cb| cb.call(spec) }
      end
      spec
    end
  end
end

# ==============================================================================
# DiscoveryPopup — Editable `res://scenes/discovery_popup.tscn` Fade Toast
# ==============================================================================
@[Tool]
node DiscoveryPopup < Control do
  signal discovery_shown(display_name : String)

  @[Export(range: 0.05_f32..2.0_f32, step: 0.05_f32)]
  property fade_in_duration : Float32 = 0.30_f32

  @[Export(range: 0.20_f32..6.0_f32, step: 0.05_f32)]
  property hold_duration : Float32 = 1.85_f32

  @[Export(range: 0.05_f32..2.5_f32, step: 0.05_f32)]
  property fade_out_duration : Float32 = 0.55_f32

  @[Export]
  property message_suffix : String = " has been discovered!"

  enum Phase : Int64
    Idle    = 0
    FadeIn  = 1
    Hold    = 2
    FadeOut = 3
  end

  getter phase : Phase = Phase::Idle
  getter current_alpha : Float32 = 0.0_f32
  getter current_message : String = ""

  @phase_elapsed : Float32 = 0.0_f32
  @queue : ::Array(String) = [] of String
  @message_label : Godot::Label? = nil

  def active? : Bool
    @phase != Phase::Idle
  end

  def queued_count : Int32
    @queue.size
  end

  def _ready : Void
    cache_label_node!
    if !@pointer.null? && alive?
      set_mouse_filter(Godot::Control::MouseFilter::MouseFilterIgnore)
      if Godot.editor_hint?
        # Keep visible in Godot's 2D Scene Editor so the user can freely inspect and style it!
        set_visible(true)
        set_modulate(Color.new(1.0_f32, 1.0_f32, 1.0_f32, 1.0_f32))
        set_process(false)
      else
        apply_alpha!(0.0_f32)
        set_process(true)
      end
    end
  end

  def announce!(display_name : String) : Void
    clean = display_name.strip
    return if clean.empty?
    msg = "#{clean}#{@message_suffix}"

    if @phase == Phase::Idle
      start_message!(clean, msg)
    else
      @queue << clean unless @queue.includes?(clean)
      # Gently speed up fade-out if another discovery is waiting in the queue
      if @phase == Phase::Hold && @phase_elapsed > @hold_duration * 0.45_f32
        @phase = Phase::FadeOut
        @phase_elapsed = 0.0_f32
      end
    end
  end

  def _process(delta : Float64) : Void
    return if Godot.editor_hint?
    step_popup!(delta.to_f32)
  end

  def step_popup!(dt : Float32) : Float32
    return @current_alpha if dt <= 0.0_f32 || @phase == Phase::Idle
    @phase_elapsed += dt

    case @phase
    when Phase::FadeIn
      dur = Math.max(@fade_in_duration, 0.02_f32)
      t = (@phase_elapsed / dur).clamp(0.0_f32, 1.0_f32)
      # Smooth ease-out fade in
      eased = 1.0_f32 - (1.0_f32 - t) * (1.0_f32 - t)
      apply_alpha!(eased)
      if t >= 1.0_f32
        @phase = Phase::Hold
        @phase_elapsed = 0.0_f32
      end
    when Phase::Hold
      apply_alpha!(1.0_f32)
      if @phase_elapsed >= Math.max(@hold_duration, 0.05_f32)
        @phase = Phase::FadeOut
        @phase_elapsed = 0.0_f32
      end
    when Phase::FadeOut
      dur = Math.max(@fade_out_duration, 0.02_f32)
      t = (@phase_elapsed / dur).clamp(0.0_f32, 1.0_f32)
      apply_alpha!(1.0_f32 - t * t)
      if t >= 1.0_f32
        if @queue.empty?
          @phase = Phase::Idle
          @phase_elapsed = 0.0_f32
          apply_alpha!(0.0_f32)
        else
          next_name = @queue.shift
          start_message!(next_name, "#{next_name}#{@message_suffix}")
        end
      end
    end
    @current_alpha
  end

  private def start_message!(display_name : String, formatted_msg : String) : Void
    @current_message = formatted_msg
    @phase = Phase::FadeIn
    @phase_elapsed = 0.0_f32
    cache_label_node! if @message_label.nil?
    if (lbl = @message_label) && !lbl.pointer.null? && lbl.alive?
      lbl.set_text(formatted_msg)
    end
    apply_alpha!(0.01_f32)
    if !@pointer.null? && alive?
      emit(discovery_shown, display_name)
    end
  end

  private def apply_alpha!(alpha : Float32) : Void
    @current_alpha = alpha.clamp(0.0_f32, 1.0_f32)
    return if @pointer.null? || !alive?
    set_visible(@current_alpha > 0.002_f32)
    set_modulate(Color.new(1.0_f32, 1.0_f32, 1.0_f32, @current_alpha))
  end

  private def cache_label_node! : Void
    return if @pointer.null? || !alive?
    if uniq = get_node_or_null("%MessageLabel").try(&.godot_as?(Godot::Label))
      @message_label = uniq
      return
    end
    if direct = get_node_or_null("BannerPanel/Margin/MessageLabel").try(&.godot_as?(Godot::Label))
      @message_label = direct
      return
    end
    (self * "**").each do |child|
      if lbl = child.godot_as?(Godot::Label)
        @message_label = lbl
        return
      end
    end
  end
end

# ==============================================================================
# WorldPotionomicon — Physical 3D Interactable Spellbook (`potionomicon.png`)
# ==============================================================================
@[Tool]
node WorldPotionomicon < RigidBody3D do
  @[Export(range: 0.12_f32..1.50_f32, step: 0.02_f32)]
  property world_size : Float32 = 0.42_f32

  @[Export]
  property billboard_sprite : Bool = true

  @[Export]
  property attach_to : String = ""

  @[Export]
  property func_godot_properties : Godot::Dictionary = Godot::Dictionary.new

  def func_godot_properties=(props : Godot::Dictionary)
    @func_godot_properties = props
    _func_godot_apply_properties(props) if !@pointer.null? && alive?
  end

  def _ready : Void
    configure_physics_body!
    rebuild_visuals!
    set_freeze_enabled(Godot.editor_hint?) unless @pointer.null? || !alive?
  end

  def _func_godot_apply_properties(props : Godot::Dictionary) : Void
    @func_godot_properties = props
    if props.has_key?("name")
      nm = (props["name"].as_s rescue "").strip
      set_name(nm) if !nm.empty? && alive?
    end
    if props.has_key?("attach_to")
      @attach_to = (props["attach_to"].as_s rescue "").strip
      set_meta("attach_to", @attach_to) if !@attach_to.empty? && alive?
    end
    Helpers.apply_point_entity_angles!(self, props) if alive?
    rebuild_visuals! if alive?
  end

  def on_map_build : Void
    _func_godot_build_complete
  end

  def _func_godot_build_complete : Void
    configure_physics_body!
    rebuild_visuals!
  end

  def configure_physics_body! : Void
    return if @pointer.null? || !alive?
    set_collision_layer(Alchemy::ITEM_COLLISION_LAYER)
    set_collision_mask(Alchemy::ITEM_COLLISION_MASK)
    set_physics_material_override(
      Alchemy.build_item_physics_material(
        friction: 1.35_f64,
        bounce: 0.22_f64,
        rough: false,
        absorbent: false
      )
    )
    set_mass(0.55_f64)
    set_linear_damp(0.85_f64)
    set_angular_damp(4.5_f64)
    set_use_continuous_collision_detection(true)
  end

  def self.load_book_texture : Godot::Texture2D?
    return nil unless Godot::Bridge.init_done?
    if Godot::ResourceLoader.exists(Alchemy::POTIONOMICON_TEX_PATH)
      res = Godot::ResourceLoader.load(Alchemy::POTIONOMICON_TEX_PATH)
      return res.godot_as?(Godot::Texture2D) unless res.pointer.null?
    end
    if Godot::FileAccess.file_exists(Alchemy::POTIONOMICON_TEX_PATH)
      img = Godot::Image.load_from_file(Alchemy::POTIONOMICON_TEX_PATH)
      if !img.pointer.null? && !img.is_empty
        tex = Godot::ImageTexture.create_from_image(img)
        return tex unless tex.pointer.null?
      end
    end
    Alchemy::PlaceholderTextures.for_color("potionomicon", Color.new(0.24_f32, 0.48_f32, 0.65_f32, 1.0_f32), 32)
  end

  def collider_radius : Float32
    ext = @world_size.clamp(0.12_f32, 1.50_f32)
    Math.max(ext * 0.53_f32, 0.14_f32)
  end

  def rebuild_visuals! : Void
    return if @pointer.null? || !alive?
    ext = @world_size.clamp(0.12_f32, 1.50_f32)
    col_rad = Math.max(ext * 0.53_f32, 0.14_f32)

    col_node = get_node_or_null("BookCollider").try(&.godot_as?(Godot::CollisionShape3D))
    if col_node.nil? || !col_node.not_nil!.alive?
      col_node = Godot.create(Godot::CollisionShape3D)
      col_node.set_name("BookCollider")
      add_child(col_node)
    end
    sph = Godot::SphereShape3D.create
    sph.radius = col_rad.to_f64
    col_node.not_nil!.set_shape(sph)
    col_node.not_nil!.set_position(Vector3.new(0.0_f32, col_rad, 0.0_f32))
    set_center_of_mass_mode(Godot::RigidBody3D::CenterOfMassMode::CenterOfMassModeCustom)
    set_center_of_mass(Vector3.new(0.0_f32, col_rad, 0.0_f32))

    spr = get_node_or_null("BookSprite").try(&.godot_as?(Godot::Sprite3D))
    if spr.nil? || !spr.not_nil!.alive?
      spr = Godot.create(Godot::Sprite3D)
      spr.set_name("BookSprite")
      add_child(spr)
    end
    s = spr.not_nil!
    s.set_position(Vector3.new(0.0_f32, col_rad, 0.0_f32))
    bboard_mode = @billboard_sprite ? 2_i64 : 0_i64
    book_tex = WorldPotionomicon.load_book_texture
    if t = book_tex
      s.set_texture(t)
      max_dim = Math.max(Math.max(t.get_width.to_f32, t.get_height.to_f32), 1.0_f32)
      s.call("set_pixel_size", (ext / max_dim).to_f64)
    end
    Alchemy.apply_world_sprite_lighting!(s, book_tex, glass: false, billboard_mode: bboard_mode)
  end
end

# ==============================================================================
# PotionomiconOverlay — Bottom-25% Two-Page Spread & Deformable Page-Turn Mesh
# ==============================================================================
node PotionomiconOverlay < Control do
  PAGE_VP_WIDTH  = 320_i32
  PAGE_VP_HEIGHT = 232_i32
  MESH_COLS      =  36_i32
  MESH_ROWS      =  24_i32

  UNDISCOVERED_TITLE = "???"
  UNDISCOVERED_DESC  = "??? ??? ???\nCraft or touch this item to reveal its entry."

  signal spread_changed(spread_index : Int64)

  private class PageRenderSlot
    getter viewport : Godot::SubViewport
    getter bg_rect : Godot::ColorRect
    getter icon_rect : Godot::TextureRect
    getter name_label : Godot::Label
    getter desc_label : Godot::Label
    getter page_num_label : Godot::Label
    property rendered_item_id : String = ""
    property rendered_discovered : Bool = false

    def initialize(
      @viewport : Godot::SubViewport,
      @bg_rect : Godot::ColorRect,
      @icon_rect : Godot::TextureRect,
      @name_label : Godot::Label,
      @desc_label : Godot::Label,
      @page_num_label : Godot::Label,
    )
    end
  end

  getter held_side : Alchemy::HandSide = Alchemy::HandSide::Left
  getter spread_index : Int32 = 0
  getter? is_open : Bool = false
  getter? is_dragging_turn : Bool = false
  getter turn_progress : Float32 = 0.0_f32
  getter turn_direction : Int32 = 0 # +1 = next spread (right-to-left), -1 = prev spread (left-to-right), 0 = flat

  property journal_override : Alchemy::DiscoveryJournal? = nil
  property ingredient_list_override : IngredientList? = nil

  @target_turn_progress : Float32 = 0.0_f32
  @animating_turn : Bool = false
  @committing_turn : Bool = false
  @drag_velocity : Float32 = 0.0_f32
  @drag_pixels_for_full_turn : Float32 = 220.0_f32

  @book_frame : Godot::Control? = nil
  @cover_rect : Godot::ColorRect? = nil
  @left_page_tex_rect : Godot::TextureRect? = nil
  @right_page_tex_rect : Godot::TextureRect? = nil
  @spine_rect : Godot::ColorRect? = nil
  @curl_shadow_rect : Godot::ColorRect? = nil

  @spine_pivot : Godot::Node2D? = nil
  @deformable_mesh : Godot::ArrayMesh? = nil
  @turn_mesh_under : Godot::MeshInstance2D? = nil
  @turn_mesh_over : Godot::MeshInstance2D? = nil
  @mat_under : Godot::ShaderMaterial? = nil
  @mat_over : Godot::ShaderMaterial? = nil

  @base_left_slot : PageRenderSlot? = nil
  @base_right_slot : PageRenderSlot? = nil
  @sheet_front_slot : PageRenderSlot? = nil
  @sheet_back_slot : PageRenderSlot? = nil

  @current_page_size : Vector2 = Vector2.new(236.0_f32, 172.0_f32)

  def deformable_page_mesh : Godot::ArrayMesh?
    @deformable_mesh
  end

  def book_frame_control : Godot::Control?
    @book_frame
  end

  def active_journal : Alchemy::DiscoveryJournal
    @journal_override || Alchemy::DiscoveryJournal.active
  end

  def active_ingredient_list : IngredientList
    @ingredient_list_override || IngredientList.load_master
  end

  def catalog_specs : ::Array(Alchemy::IngredientSpec)
    list = active_ingredient_list
    list.ensure_defaults_if_empty!
    list.ingredients.map(&.to_spec)
  end

  def total_pages : Int32
    Math.max(2, ((catalog_specs.size + 1) // 2) * 2)
  end

  def max_spread_index : Int32
    Math.max(0, (total_pages // 2) - 1)
  end

  # Returns `{title, description, discovered, item_id}` for `page_idx` (`0`-based) so
  # both headless specs and `SubViewport` page renderers share identical formatting.
  def page_display_data(page_idx : Int32) : NamedTuple(has_item: Bool, item_id: String, title: String, description: String, discovered: Bool)
    specs = catalog_specs
    if page_idx < 0 || page_idx >= specs.size
      return {has_item: false, item_id: "", title: "", description: "", discovered: false}
    end
    spec = specs[page_idx]
    disc = active_journal.discovered?(spec.id)
    if disc
      clean_desc = spec.description.strip
      desc = clean_desc.empty? ? "Recorded alchemical substance." : clean_desc
      {has_item: true, item_id: spec.id, title: spec.display_name, description: desc, discovered: true}
    else
      {has_item: true, item_id: spec.id, title: UNDISCOVERED_TITLE, description: UNDISCOVERED_DESC, discovered: false}
    end
  end

  def _ready : Void
    if !@pointer.null? && alive?
      set("layout_mode", 1_i64)
      set_anchors_and_offsets_preset(Godot::Control::LayoutPreset::PresetFullRect)
      set_mouse_filter(Godot::Control::MouseFilter::MouseFilterIgnore)
      set_z_index(14_i64)
      build_book_ui!
      set_visible(@is_open)
      set_process(true)
    end
  end

  def open_for_hand!(side : Alchemy::HandSide, vp_sz : Vector2 = current_viewport_size) : Void
    @held_side = side
    @is_open = true
    @spread_index = @spread_index.clamp(0, max_spread_index)
    cancel_turn_immediately!
    if !@pointer.null? && alive?
      build_book_ui! if @book_frame.nil?
      layout_book_in_bottom_quarter!(vp_sz)
      refresh_spread_pages!
      set_visible(true)
    end
  end

  def close! : Void
    @is_open = false
    @is_dragging_turn = false
    cancel_turn_immediately!
    if !@pointer.null? && alive?
      set_visible(false)
    end
  end

  def refresh_spread_pages! : Void
    @spread_index = @spread_index.clamp(0, max_spread_index)
    return if @pointer.null? || !alive?
    build_book_ui! if @book_frame.nil?

    left_idx = @spread_index * 2
    right_idx = left_idx + 1

    if @turn_direction == 1
      # Forward turn (Right Page curling left):
      # - Static Left Base: current Left (`2k`)
      # - Static Right Base (revealed underneath!): next Right (`2k + 3`)
      # - Curl Sheet Front: current Right (`2k + 1`)
      # - Curl Sheet Back: next Left (`2k + 2`)
      populate_page_slot!(@base_left_slot, left_idx)
      populate_page_slot!(@base_right_slot, left_idx + 3)
      populate_page_slot!(@sheet_front_slot, right_idx)
      populate_page_slot!(@sheet_back_slot, left_idx + 2)
    elsif @turn_direction == -1
      # Backward turn (Left Page curling right):
      # - Static Left Base (revealed underneath!): prev Left (`2k - 2`)
      # - Static Right Base: current Right (`2k + 1`)
      # - Curl Sheet Front: current Left (`2k`)
      # - Curl Sheet Back: prev Right (`2k - 1`)
      populate_page_slot!(@base_left_slot, left_idx - 2)
      populate_page_slot!(@base_right_slot, right_idx)
      populate_page_slot!(@sheet_front_slot, left_idx)
      populate_page_slot!(@sheet_back_slot, left_idx - 1)
    else
      populate_page_slot!(@base_left_slot, left_idx)
      populate_page_slot!(@base_right_slot, right_idx)
    end

    sync_page_turn_visuals!
  end

  def begin_page_turn_drag! : Bool
    return false unless @is_open
    # If a previous turn was almost finished committing, finalize it so rapid flicking feels responsive!
    if @animating_turn && @committing_turn
      commit_active_turn!
    elsif @animating_turn
      cancel_turn_immediately!
    end
    @is_dragging_turn = true
    @drag_velocity = 0.0_f32
    true
  end

  # Feeds horizontal mouse motion `dx` while the hand's Secondary Use key (`TAB` / `R`) is held:
  # - Dragging left (`dx < 0`) curls the right page forward toward `spread_index + 1`.
  # - Dragging right (`dx > 0`) curls the left page backward toward `spread_index - 1`.
  def feed_page_turn_drag!(dx : Float32) : Void
    return unless @is_open && @is_dragging_turn && dx.finite?
    span = Math.max(@drag_pixels_for_full_turn, 60.0_f32)
    delta_norm = dx / span

    if @turn_direction == 0
      if dx < -0.5_f32 && @spread_index < max_spread_index
        @turn_direction = 1
        @turn_progress = (-delta_norm).clamp(0.005_f32, 0.995_f32)
        @drag_velocity = -delta_norm * 30.0_f32
        refresh_spread_pages!
      elsif dx > 0.5_f32 && @spread_index > 0
        @turn_direction = -1
        @turn_progress = delta_norm.clamp(0.005_f32, 0.995_f32)
        @drag_velocity = delta_norm * 30.0_f32
        refresh_spread_pages!
      end
      return
    end

    signed_step = @turn_direction == 1 ? -delta_norm : delta_norm
    @drag_velocity = @drag_velocity * 0.5_f32 + signed_step * 30.0_f32
    next_prog = @turn_progress + signed_step

    if next_prog <= 0.0_f32
      # Crossed back across flat neutral -> allow seamless direction reversal!
      leftover_dx = dx
      @turn_direction = 0
      @turn_progress = 0.0_f32
      refresh_spread_pages!
      if leftover_dx.abs > 2.0_f32
        feed_page_turn_drag!(leftover_dx * 0.5_f32)
      end
    elsif next_prog >= 1.0_f32
      # Full swipe completed a whole page turn mid-drag!
      commit_active_turn!
    else
      @turn_progress = next_prog.clamp(0.0_f32, 1.0_f32)
      sync_page_turn_visuals!
    end
  end

  def end_page_turn_drag! : Void
    return unless @is_dragging_turn
    @is_dragging_turn = false
    return if @turn_direction == 0

    if @turn_progress >= 0.35_f32 || (@turn_progress >= 0.22_f32 && @drag_velocity >= 2.0_f32)
      @committing_turn = true
      @target_turn_progress = 1.0_f32
      @animating_turn = true
    else
      @committing_turn = false
      @target_turn_progress = 0.0_f32
      @animating_turn = true
    end
  end

  def _process(delta : Float64) : Void
    return if Godot.editor_hint? || !@is_open
    layout_book_in_bottom_quarter!(current_viewport_size)
    step_turn!(delta.to_f32)
  end

  def step_turn!(dt : Float32) : Void
    return unless @animating_turn && dt > 0.0_f32
    speed = @committing_turn ? 4.2_f32 : 5.0_f32
    if @committing_turn
      @turn_progress = Math.min(1.0_f32, @turn_progress + speed * dt)
      if @turn_progress >= 0.999_f32
        commit_active_turn!
        return
      end
    else
      @turn_progress = Math.max(0.0_f32, @turn_progress - speed * dt)
      if @turn_progress <= 0.001_f32
        cancel_turn_immediately!
        refresh_spread_pages!
        return
      end
    end
    sync_page_turn_visuals!
  end

  private def commit_active_turn! : Void
    if @turn_direction == 1 && @spread_index < max_spread_index
      @spread_index += 1
    elsif @turn_direction == -1 && @spread_index > 0
      @spread_index -= 1
    end
    @turn_direction = 0
    @turn_progress = 0.0_f32
    @target_turn_progress = 0.0_f32
    @animating_turn = false
    @committing_turn = false
    @drag_velocity = 0.0_f32
    refresh_spread_pages!
    if !@pointer.null? && alive?
      emit(spread_changed, @spread_index.to_i64)
    end
  end

  private def cancel_turn_immediately! : Void
    @turn_direction = 0
    @turn_progress = 0.0_f32
    @target_turn_progress = 0.0_f32
    @animating_turn = false
    @committing_turn = false
    @drag_velocity = 0.0_f32
    sync_page_turn_visuals!
  end

  # Positions the two-page book spread inside the bottom ~25% of the screen,
  # docked left when held in Left Hand and docked right when held in Right Hand.
  def layout_book_in_bottom_quarter!(vp_sz : Vector2) : Rect2
    # Bottom ~25% height (clamped >= 162px so 1152x648 gives 162..168px crisp two-page spread)
    book_h = (vp_sz.y * 0.25_f32).clamp(160.0_f32, 260.0_f32)
    cover_pad = 8.0_f32
    page_h = book_h - cover_pad * 2.0_f32
    page_w = (page_h * (PAGE_VP_WIDTH.to_f32 / PAGE_VP_HEIGHT.to_f32)).round
    book_w = page_w * 2.0_f32 + cover_pad * 2.0_f32

    margin_x = 28.0_f32
    margin_bottom = 10.0_f32
    bx = @held_side == Alchemy::HandSide::Left ? margin_x : (vp_sz.x - book_w - margin_x)
    by = vp_sz.y - book_h - margin_bottom

    @current_page_size = Vector2.new(page_w, page_h)
    @drag_pixels_for_full_turn = Math.max(page_w * 0.95_f32, 120.0_f32)

    if (frame = @book_frame) && !frame.pointer.null? && frame.alive?
      frame.set_position(Vector2.new(bx, by))
      frame.set_size(Vector2.new(book_w, book_h))
    end
    if (cov = @cover_rect) && !cov.pointer.null? && cov.alive?
      cov.set_position(Vector2.zero)
      cov.set_size(Vector2.new(book_w, book_h))
    end
    if (lp = @left_page_tex_rect) && !lp.pointer.null? && lp.alive?
      lp.set_position(Vector2.new(cover_pad, cover_pad))
      lp.set_size(Vector2.new(page_w, page_h))
    end
    if (rp = @right_page_tex_rect) && !rp.pointer.null? && rp.alive?
      rp.set_position(Vector2.new(cover_pad + page_w, cover_pad))
      rp.set_size(Vector2.new(page_w, page_h))
    end
    if (sp = @spine_rect) && !sp.pointer.null? && sp.alive?
      sp.set_position(Vector2.new(cover_pad + page_w - 3.0_f32, cover_pad - 2.0_f32))
      sp.set_size(Vector2.new(6.0_f32, page_h + 4.0_f32))
    end
    if (piv = @spine_pivot) && !piv.pointer.null? && piv.alive?
      piv.set_position(Vector2.new(cover_pad + page_w, cover_pad))
    end

    sync_page_turn_visuals!
    Rect2.new(Vector2.new(bx, by), Vector2.new(book_w, book_h))
  end

  private def build_book_ui! : Void
    return if @pointer.null? || !alive? || !@book_frame.nil?

    @base_left_slot = create_page_render_slot!("BaseLeftVP")
    @base_right_slot = create_page_render_slot!("BaseRightVP")
    @sheet_front_slot = create_page_render_slot!("SheetFrontVP")
    @sheet_back_slot = create_page_render_slot!("SheetBackVP")

    frame = Godot.create(Godot::Control)
    frame.set_name("BookFrame")
    frame.set_mouse_filter(Godot::Control::MouseFilter::MouseFilterIgnore)
    add_child(frame)
    @book_frame = frame

    # Dark spellbook leather cover backing matching `potionomicon.png` palette
    cover = Godot.create(Godot::ColorRect)
    cover.set_name("BookCover")
    cover.set_mouse_filter(Godot::Control::MouseFilter::MouseFilterIgnore)
    cover.set_color(Color.new(0.14_f32, 0.13_f32, 0.24_f32, 0.96_f32))
    frame.add_child(cover)
    @cover_rect = cover

    left_rect = Godot.create(Godot::TextureRect)
    left_rect.set_name("LeftPage")
    left_rect.set_mouse_filter(Godot::Control::MouseFilter::MouseFilterIgnore)
    left_rect.call("set_expand_mode", 1_i64)
    left_rect.call("set_stretch_mode", 0_i64)
    if bl = @base_left_slot
      left_rect.set_texture(bl.viewport.get_texture)
    end
    frame.add_child(left_rect)
    @left_page_tex_rect = left_rect

    right_rect = Godot.create(Godot::TextureRect)
    right_rect.set_name("RightPage")
    right_rect.set_mouse_filter(Godot::Control::MouseFilter::MouseFilterIgnore)
    right_rect.call("set_expand_mode", 1_i64)
    right_rect.call("set_stretch_mode", 0_i64)
    if br = @base_right_slot
      right_rect.set_texture(br.viewport.get_texture)
    end
    frame.add_child(right_rect)
    @right_page_tex_rect = right_rect

    shadow = Godot.create(Godot::ColorRect)
    shadow.set_name("CurlShadow")
    shadow.set_mouse_filter(Godot::Control::MouseFilter::MouseFilterIgnore)
    shadow.set_color(Color.new(0.06_f32, 0.05_f32, 0.08_f32, 0.0_f32))
    shadow.set_visible(false)
    frame.add_child(shadow)
    @curl_shadow_rect = shadow

    spine = Godot.create(Godot::ColorRect)
    spine.set_name("BookSpine")
    spine.set_mouse_filter(Godot::Control::MouseFilter::MouseFilterIgnore)
    spine.set_color(Color.new(0.20_f32, 0.17_f32, 0.26_f32, 0.92_f32))
    frame.add_child(spine)
    @spine_rect = spine

    # Subdivided 36x24 Deformable Page-Turn Mesh anchored at the spine (`x = cover_pad + page_w`)
    piv = Godot.create(Godot::Node2D)
    piv.set_name("SpineTurnOrigin")
    frame.add_child(piv)
    @spine_pivot = piv

    mesh = build_subdivided_page_mesh!(MESH_COLS, MESH_ROWS)
    @deformable_mesh = mesh

    @mat_under = build_page_turn_shader_material(render_back_half: false)
    @mat_over = build_page_turn_shader_material(render_back_half: true)

    under_mi = Godot.create(Godot::MeshInstance2D)
    under_mi.set_name("TurnMeshUnder")
    under_mi.set_mesh(mesh)
    if mu = @mat_under
      under_mi.set_material(mu)
    end
    under_mi.set_visible(false)
    piv.add_child(under_mi)
    @turn_mesh_under = under_mi

    over_mi = Godot.create(Godot::MeshInstance2D)
    over_mi.set_name("TurnMeshOver")
    over_mi.set_mesh(mesh)
    if mo = @mat_over
      over_mi.set_material(mo)
    end
    over_mi.set_visible(false)
    piv.add_child(over_mi)
    @turn_mesh_over = over_mi

    layout_book_in_bottom_quarter!(current_viewport_size)
  end

  private def build_subdivided_page_mesh!(cols : Int32, rows : Int32) : Godot::ArrayMesh
    st = Godot::SurfaceTool.create
    st.begin(Godot::Mesh::PrimitiveType::PrimitiveTriangles)

    c_cnt = Math.max(cols, 4)
    r_cnt = Math.max(rows, 4)

    (0..r_cnt).each do |ry|
      v = ry.to_f32 / r_cnt.to_f32
      (0..c_cnt).each do |cx|
        u = cx.to_f32 / c_cnt.to_f32
        st.set_uv(Vector2.new(u, v))
        # Wide AABB vertex footprint `[-320..320] x [0..260]` so 2D frustum culling
        # never clips the shader-deformed curl on either side of the book spine!
        st.add_vertex(Vector3.new((u * 2.0_f32 - 1.0_f32) * 320.0_f32, v * 260.0_f32, 0.0_f32))
      end
    end

    stride = c_cnt + 1
    (0...r_cnt).each do |ry|
      (0...c_cnt).each do |cx|
        i00 = (ry * stride + cx).to_i64
        i10 = i00 + 1_i64
        i01 = ((ry + 1) * stride + cx).to_i64
        i11 = i01 + 1_i64

        st.add_index(i00)
        st.add_index(i10)
        st.add_index(i01)

        st.add_index(i10)
        st.add_index(i11)
        st.add_index(i01)
      end
    end

    st.commit
  end

  private def build_page_turn_shader_material(render_back_half : Bool) : Godot::ShaderMaterial?
    return nil unless Godot::ResourceLoader.exists(Alchemy::PAGE_TURN_SHADER_PATH)
    shader = Godot::ResourceLoader.load(Alchemy::PAGE_TURN_SHADER_PATH).godot_as?(Godot::Shader)
    return nil unless shader && !shader.pointer.null? && shader.alive?

    mat = Godot::ShaderMaterial.create
    mat.set_shader(shader)
    mat.call("set_shader_parameter", "render_back_half", render_back_half)
    if sf = @sheet_front_slot
      mat.call("set_shader_parameter", "front_tex", sf.viewport.get_texture)
    end
    if sb = @sheet_back_slot
      mat.call("set_shader_parameter", "back_tex", sb.viewport.get_texture)
    end
    mat
  end

  private def create_page_render_slot!(vp_name : String) : PageRenderSlot
    vp = Godot.create(Godot::SubViewport)
    vp.set_name(vp_name)
    vp.set_size(Vector2i.new(PAGE_VP_WIDTH, PAGE_VP_HEIGHT))
    vp.set_disable_3d(true)
    vp.set_transparent_background(false)
    vp.set_handle_input_locally(false)
    vp.set_update_mode(Godot::SubViewport::UpdateMode::UpdateAlways)
    add_child(vp)

    pw = PAGE_VP_WIDTH.to_f32
    ph = PAGE_VP_HEIGHT.to_f32

    # Warm parchment page surface + subtle inner border
    outer_border = Godot.create(Godot::ColorRect)
    outer_border.set_position(Vector2.zero)
    outer_border.set_size(Vector2.new(pw, ph))
    outer_border.set_color(Color.new(0.79_f32, 0.73_f32, 0.61_f32, 1.0_f32))
    vp.add_child(outer_border)

    bg = Godot.create(Godot::ColorRect)
    bg.set_position(Vector2.new(3.0_f32, 3.0_f32))
    bg.set_size(Vector2.new(pw - 6.0_f32, ph - 6.0_f32))
    bg.set_color(Color.new(0.93_f32, 0.89_f32, 0.79_f32, 1.0_f32))
    vp.add_child(bg)

    icon = Godot.create(Godot::TextureRect)
    icon.set_name("ItemIcon")
    icon.set_position(Vector2.new(14.0_f32, 14.0_f32))
    icon.set_size(Vector2.new(72.0_f32, 72.0_f32))
    icon.call("set_expand_mode", 1_i64)
    icon.call("set_stretch_mode", 5_i64)
    icon.call("set_texture_filter", 1_i64) # Nearest-neighbor pixel art crispness
    vp.add_child(icon)

    name_lbl = Godot.create(Godot::Label)
    name_lbl.set_name("ItemName")
    name_lbl.set_position(Vector2.new(96.0_f32, 20.0_f32))
    name_lbl.set_size(Vector2.new(pw - 110.0_f32, 58.0_f32))
    name_lbl.call("set_autowrap_mode", 3_i64) # AUTOWRAP_WORD_SMART
    name_lbl.call("set_vertical_alignment", 1_i64)
    name_lbl.call("add_theme_font_size_override", "font_size", 18_i64)
    vp.add_child(name_lbl)

    divider = Godot.create(Godot::ColorRect)
    divider.set_position(Vector2.new(16.0_f32, 92.0_f32))
    divider.set_size(Vector2.new(pw - 32.0_f32, 2.0_f32))
    divider.set_color(Color.new(0.72_f32, 0.65_f32, 0.53_f32, 0.75_f32))
    vp.add_child(divider)

    desc_lbl = Godot.create(Godot::Label)
    desc_lbl.set_name("ItemDescription")
    desc_lbl.set_position(Vector2.new(16.0_f32, 102.0_f32))
    desc_lbl.set_size(Vector2.new(pw - 32.0_f32, ph - 128.0_f32))
    desc_lbl.call("set_autowrap_mode", 3_i64)
    desc_lbl.call("add_theme_font_size_override", "font_size", 14_i64)
    vp.add_child(desc_lbl)

    pnum_lbl = Godot.create(Godot::Label)
    pnum_lbl.set_name("PageNum")
    pnum_lbl.set_position(Vector2.new(pw - 56.0_f32, ph - 26.0_f32))
    pnum_lbl.set_size(Vector2.new(42.0_f32, 20.0_f32))
    pnum_lbl.call("set_horizontal_alignment", 2_i64)
    pnum_lbl.call("add_theme_font_size_override", "font_size", 12_i64)
    pnum_lbl.call("add_theme_color_override", "font_color", Color.new(0.45_f32, 0.39_f32, 0.32_f32, 0.85_f32))
    vp.add_child(pnum_lbl)

    PageRenderSlot.new(vp, bg, icon, name_lbl, desc_lbl, pnum_lbl)
  end

  private def populate_page_slot!(slot_opt : PageRenderSlot?, page_idx : Int32) : Void
    return unless slot = slot_opt
    data = page_display_data(page_idx)

    unless data[:has_item]
      slot.rendered_item_id = ""
      slot.rendered_discovered = false
      slot.icon_rect.set_visible(false)
      slot.name_label.set_text("")
      slot.desc_label.set_text("")
      slot.page_num_label.set_text(page_idx >= 0 ? "#{page_idx + 1}" : "")
      return
    end

    list = active_ingredient_list
    spec = list.find_spec(data[:item_id])
    tex = list.find(data[:item_id]).try(&.effective_texture) ||
          (spec ? (Alchemy.load_default_texture_for(spec.id) || Alchemy::PlaceholderTextures.for_color(spec.id, spec.color, 32)) : nil)

    slot.rendered_item_id = data[:item_id]
    slot.rendered_discovered = data[:discovered]
    slot.icon_rect.set_visible(true)
    slot.icon_rect.set_texture(tex) if tex
    slot.name_label.set_text(data[:title])
    slot.desc_label.set_text(data[:description])
    slot.page_num_label.set_text("#{page_idx + 1}")

    if data[:discovered]
      slot.bg_rect.set_color(Color.new(0.93_f32, 0.89_f32, 0.79_f32, 1.0_f32))
      slot.icon_rect.set_self_modulate(Color.new(1.0_f32, 1.0_f32, 1.0_f32, 1.0_f32))
      slot.name_label.call("add_theme_color_override", "font_color", Color.new(0.16_f32, 0.12_f32, 0.10_f32, 1.0_f32))
      slot.desc_label.call("add_theme_color_override", "font_color", Color.new(0.26_f32, 0.21_f32, 0.17_f32, 1.0_f32))
    else
      # Greyed-out page tone, dark greyed silhouette icon, and muted grey redacted text
      slot.bg_rect.set_color(Color.new(0.84_f32, 0.83_f32, 0.81_f32, 1.0_f32))
      slot.icon_rect.set_self_modulate(Color.new(0.25_f32, 0.25_f32, 0.28_f32, 0.52_f32))
      slot.name_label.call("add_theme_color_override", "font_color", Color.new(0.46_f32, 0.45_f32, 0.44_f32, 0.90_f32))
      slot.desc_label.call("add_theme_color_override", "font_color", Color.new(0.50_f32, 0.49_f32, 0.48_f32, 0.85_f32))
    end
  end

  private def sync_page_turn_visuals! : Void
    return if @pointer.null? || !alive?
    turning = @turn_direction != 0 && @turn_progress > 0.0005_f32

    @turn_mesh_under.try(&.set_visible(turning))
    @turn_mesh_over.try(&.set_visible(turning))

    if sh = @curl_shadow_rect
      if turning
        sh.set_visible(true)
        arch = Math.sin(@turn_progress * Math::PI.to_f32).to_f32
        pw = @current_page_size.x
        ph = @current_page_size.y
        cover_pad = 8.0_f32
        fold_x = if @turn_direction == 1
                   cover_pad + pw + pw * (1.0_f32 - @turn_progress) - 18.0_f32
                 else
                   cover_pad + pw * @turn_progress - 18.0_f32
                 end
        sh.set_position(Vector2.new(fold_x.clamp(cover_pad, cover_pad + pw * 2.0_f32 - 36.0_f32), cover_pad))
        sh.set_size(Vector2.new(36.0_f32, ph))
        sh.set_color(Color.new(0.05_f32, 0.04_f32, 0.07_f32, (0.28_f32 * arch).clamp(0.0_f32, 0.35_f32)))
      else
        sh.set_visible(false)
      end
    end

    return unless turning
    dir_f = @turn_direction >= 0 ? 1.0_f32 : -1.0_f32
    {@mat_under, @mat_over}.each do |mat_opt|
      if (mat = mat_opt) && !mat.pointer.null? && mat.alive?
        mat.call("set_shader_parameter", "page_size", @current_page_size)
        mat.call("set_shader_parameter", "turn_progress", @turn_progress)
        mat.call("set_shader_parameter", "turn_dir", dir_f)
      end
    end
  end

  private def current_viewport_size : Vector2
    if !@pointer.null? && alive? && is_inside_tree
      if vp = get_viewport
        vr = vp.get_visible_rect
        if vr.size.x >= 100.0_f32 && vr.size.y >= 100.0_f32
          return vr.size
        end
      end
    end
    Vector2.new(1152.0_f32, 648.0_f32)
  end
end
