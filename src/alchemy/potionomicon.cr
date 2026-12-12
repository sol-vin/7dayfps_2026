# ==============================================================================
# Potionomicon — Discovery Journal, Editable Toast Popup, 3D World Book &
#                Bottom-25% Dual-Page Compendium with Deformable Page-Curl Mesh
# ==============================================================================

module Alchemy
  POTIONOMICON_TEX_PATH     = "res://textures/items/potionomicon.png"
  DISCOVERY_POPUP_SCENE     = "res://scenes/discovery_popup.tscn"
  PAGE_TURN_SHADER_PATH     = "res://shaders/page_turn.gdshader"

  enum BookSection : Int64
    Seeds       = 0
    Ingredients = 1
    Pastes      = 2
    Potions     = 3

    def chapter_label : String
      case self
      when Seeds       then "SECTION I"
      when Ingredients then "SECTION II"
      when Pastes      then "SECTION III"
      else                  "SECTION IV"
      end
    end

    def title : String
      case self
      when Seeds       then "Seeds"
      when Ingredients then "Ingredients"
      when Pastes      then "Pastes"
      else                  "Potions"
      end
    end

    def cover_heading : String
      title.upcase
    end

    def running_header : String
      "#{chapter_label}  ·  #{cover_heading}"
    end

    def subtitle : String
      case self
      when Seeds       then "Botanical Spores, Tubers & Infernal Kernels"
      when Ingredients then "Raw Herbs, Spoils & Cavern Curiosities"
      when Pastes      then "Crushed Herbal Concentrates & Unguents"
      else                  "Distilled Essences, Elixirs & Dubious Brews"
      end
    end

    def epigraph : String
      case self
      when Seeds
        "Plant in fertile pot soil and allow mature vines to bear alchemical harvest."
      when Ingredients
        "Foraged herbs and dungeon specimens ready to feed directly into the Potion Orb."
      when Pastes
        "Dense concentrates formed by shaking matching raw herbs together in the Orb."
      else
        "Flasked concoctions, volatile reagents, and questionable wizard beverages."
      end
    end

    def accent_color : Godot::Color
      case self
      when Seeds       then Godot::Color.new(0.22_f32, 0.44_f32, 0.19_f32, 1.0_f32)
      when Ingredients then Godot::Color.new(0.17_f32, 0.39_f32, 0.34_f32, 1.0_f32)
      when Pastes      then Godot::Color.new(0.52_f32, 0.34_f32, 0.12_f32, 1.0_f32)
      else                  Godot::Color.new(0.45_f32, 0.16_f32, 0.36_f32, 1.0_f32)
      end
    end
  end

  struct BookPageEntry
    property is_cover : Bool
    property section : BookSection
    property item_id : String
    property display_name : String
    property badge : String
    property description : String
    property color : Godot::Color

    def initialize(
      @is_cover : Bool,
      @section : BookSection,
      @item_id : String = "",
      @display_name : String = "",
      @badge : String = "",
      @description : String = "",
      @color : Godot::Color = Godot::Color.new(0.5_f32, 0.5_f32, 0.5_f32, 1.0_f32),
    )
    end
  end

  # Tracks which `IngredientList` and `PlantList` seed items the player has discovered
  # (via picking up / touching or brewing / mixing) and fires one-time discovery callbacks.
  class DiscoveryJournal
    alias Listener = IngredientSpec -> Nil

    @@active : DiscoveryJournal = DiscoveryJournal.new

    def self.active : DiscoveryJournal
      @@active
    end

    @discovered_ids : Set(String) = Set(String).new
    @keyed_listeners : Hash(UInt64, Listener) = Hash(UInt64, Listener).new
    @listeners : ::Array(Listener) = [] of Listener
    @congrats_announced : Bool = false

    getter? congrats_announced : Bool

    def discovered_ids : Set(String)
      @discovered_ids
    end

    def discovered_count : Int32
      @discovered_ids.size
    end

    def reset! : self
      @discovered_ids.clear
      @congrats_announced = false
      self
    end

    # Authoritative set of all discoverable item & seed IDs across all 4 sections of the Potionomicon.
    def self.required_catalog_ids(
      list : IngredientList? = nil,
      plant_list : PlantList? = nil,
    ) : Set(String)
      ids = Set(String).new
      resolved_plants = plant_list || PlantList.load_master
      resolved_plants.ensure_defaults_if_empty!
      resolved_plants.plants.each do |pdef|
        sid = pdef.normalized_seed_id
        ids << sid unless sid.empty?
      end
      resolved_list = list || IngredientList.load_master
      resolved_list.ensure_defaults_if_empty!
      resolved_list.ingredients.each do |idef|
        iid = idef.normalized_id
        ids << iid unless iid.empty?
      end
      ids
    end

    def total_catalog_count(list : IngredientList? = nil, plant_list : PlantList? = nil) : Int32
      DiscoveryJournal.required_catalog_ids(list, plant_list).size
    end

    def completed?(list : IngredientList? = nil, plant_list : PlantList? = nil) : Bool
      req = DiscoveryJournal.required_catalog_ids(list, plant_list)
      return false if req.empty?
      req.all? { |id| @discovered_ids.includes?(id) }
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

    # Attempts to unlock `ingredient_id` against `list` (or `plant_list` for plant seeds).
    # Returns the newly unlocked `IngredientSpec` ONLY on the very first unlock;
    # returns `nil` if already discovered, anonymous (`__mix:...`), or unknown.
    def discover!(
      ingredient_id : String,
      list : IngredientList? = nil,
      notify : Bool = true,
      plant_list : PlantList? = nil,
    ) : IngredientSpec?
      clean = ingredient_id.strip.downcase
      return nil if clean.empty? || clean.starts_with?("__mix:")
      return nil if @discovered_ids.includes?(clean)

      resolved_list = list || IngredientList.load_master
      spec = resolved_list.find_spec(clean)
      if spec.nil?
        resolved_plants = plant_list || PlantList.load_master
        if pspec = resolved_plants.find_spec_by_seed_id(clean)
          spec = IngredientSpec.new(
            id: pspec.seed_id,
            display_name: pspec.seed_display_name,
            color: pspec.seed_color,
            world_size: pspec.seed_world_size,
            description: pspec.description
          )
        end
      end
      return nil unless spec

      @discovered_ids << spec.id
      if notify
        @listeners.each { |cb| cb.call(spec) }
        @keyed_listeners.each_value { |cb| cb.call(spec) }
        if !@congrats_announced && completed?(resolved_list, plant_list)
          @congrats_announced = true
          src_3d = WorldPotionOrb.active_world_orbs.first?
          Dialog::PotionOrbVoices.trigger_congrats!(source_3d: src_3d)
        end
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
  DEFAULT_WORLD_SIZE = 0.84_f32

  @[Export(range: 0.12_f32..2.50_f32, step: 0.02_f32)]
  property world_size : Float32 = DEFAULT_WORLD_SIZE

  @[Export]
  property billboard_sprite : Bool = true

  @[Export]
  property attach_to : String = ""

  @[Export]
  property func_godot_properties : Godot::Dictionary = Godot::Dictionary.new

  BOOK_IMPACT_SFX_COOLDOWN = 0.11_f32
  BOOK_MIN_IMPACT_SPEED    = 0.55_f32
  BOOK_HARD_THROW_SPEED    = 3.80_f32

  getter last_impact_sfx_bank : Audio::SfxBank? = nil
  getter last_impact_sfx_path : String = ""

  @prev_physics_vel : Vector3 = Vector3.zero
  @has_prev_physics_vel : Bool = false
  @impact_sfx_cooldown : Float32 = 0.0_f32
  @startup_sfx_grace : Float32 = 0.35_f32

  def func_godot_properties=(props : Godot::Dictionary)
    @func_godot_properties = props
    _func_godot_apply_properties(props) if !@pointer.null? && alive?
  end

  def _ready : Void
    configure_physics_body!
    rebuild_visuals!
    if !@pointer.null? && alive?
      set_freeze_enabled(Godot.editor_hint?)
      set_physics_process(!Godot.editor_hint?)
    end
  end

  # Seeds initial drop/throw kinematics from `PlayerHands` and arms collision SFX immediately
  # so point-blank throws trigger impact foley on tick 1 without startup settle delay.
  def seed_launch_velocity!(lin_vel : Vector3, ang_vel : Vector3 = Vector3.zero) : Void
    if !@pointer.null? && alive?
      set_linear_velocity(lin_vel)
      set_angular_velocity(ang_vel)
      set_contact_monitor(true)
      set_max_contacts_reported(4_i64)
      set_physics_process(!Godot.editor_hint?)
    end
    @prev_physics_vel = lin_vel
    @has_prev_physics_vel = true
    @startup_sfx_grace = 0.0_f32
  end

  def step_impact_cooldown!(dt : Float32) : Void
    return if dt <= 0.0_f32
    @impact_sfx_cooldown = Math.max(0.0_f32, @impact_sfx_cooldown - dt)
    @startup_sfx_grace = Math.max(0.0_f32, @startup_sfx_grace - dt)
  end

  def _physics_process(delta : Float64) : Void
    return if Godot.editor_hint?
    dt = delta.to_f32
    return if dt <= 0.0001_f32

    step_impact_cooldown!(dt)

    vel_now = get_linear_velocity
    contacts = get_contact_count
    if @has_prev_physics_vel && contacts > 0_i64 && @startup_sfx_grace <= 0.001_f32
      raw_dv = (vel_now - @prev_physics_vel).length
      motion_peak = Math.max(@prev_physics_vel.length, vel_now.length)
      if motion_peak >= 0.38_f32 && raw_dv >= BOOK_MIN_IMPACT_SPEED
        handle_collision_impact!(raw_dv)
      end
    end

    @prev_physics_vel = vel_now
    @has_prev_physics_vel = true
  end

  # Plays 3D spatial book impact foley scaled by collision `impact_speed` (`m/s`):
  # - `>= 3.8 m/s` (thrown book slam): `book throw 1..13.wav`
  # - `0.55 .. 3.8 m/s` (drop, tumble, or secondary bounce): `book flopping around 1..11.wav`
  def handle_collision_impact!(impact_speed : Float32, contact_pos : Vector3? = nil) : Audio::SfxBank?
    return nil unless impact_speed.finite? && impact_speed >= BOOK_MIN_IMPACT_SPEED
    return nil if @impact_sfx_cooldown > 0.001_f32

    @impact_sfx_cooldown = BOOK_IMPACT_SFX_COOLDOWN
    pos = contact_pos || begin
      if !@pointer.null? && alive?
        base_p = is_inside_tree ? global_position : position
        base_p + Vector3.new(0.0_f32, collider_radius, 0.0_f32)
      else
        Vector3.zero
      end
    end

    bank, vol_db, p_min, p_max = if impact_speed >= BOOK_HARD_THROW_SPEED
                                   {
                                     Audio::SfxBank::BookThrow,
                                     Audio.impact_speed_to_volume_db(impact_speed, BOOK_HARD_THROW_SPEED, 14.5_f32, -6.5_f32, 0.5_f32),
                                     0.95_f32,
                                     1.05_f32,
                                   }
                                 else
                                   {
                                     Audio::SfxBank::BookFlop,
                                     Audio.impact_speed_to_volume_db(impact_speed, BOOK_MIN_IMPACT_SPEED, BOOK_HARD_THROW_SPEED, -15.5_f32, -2.5_f32),
                                     0.96_f32,
                                     1.06_f32,
                                   }
                                 end

    @last_impact_sfx_bank = bank
    if played = SfxManager.play_3d!(bank, pos, vol_db, p_min, p_max, context: self)
      @last_impact_sfx_path = played
    end
    bank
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
    set_contact_monitor(true)
    set_max_contacts_reported(4_i64)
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
    ext = @world_size.clamp(0.12_f32, 2.50_f32)
    Math.max(ext * 0.53_f32, 0.14_f32)
  end

  def rebuild_visuals! : Void
    return if @pointer.null? || !alive?
    ext = @world_size.clamp(0.12_f32, 2.50_f32)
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
# PotionomiconOverlay — Tall Portrait Two-Page Compendium & Deformable Page-Turn Mesh
# ==============================================================================
node PotionomiconOverlay < Control do
  PAGE_VP_WIDTH  = 380_i32
  PAGE_VP_HEIGHT = 520_i32
  MESH_COLS      =  40_i32
  MESH_ROWS      =  36_i32
  BOOK_COVER_PAD =  12.0_f32

  UNDISCOVERED_TITLE = "???"
  UNDISCOVERED_DESC  = "??? ??? ???\nCraft or touch this item to reveal its entry."

  signal spread_changed(spread_index : Int64)

  private class PageRenderSlot
    getter viewport : Godot::SubViewport
    getter frame_border : Godot::ColorRect
    getter bg_rect : Godot::ColorRect
    getter section_header_label : Godot::Label
    getter top_rule : Godot::ColorRect
    getter icon_frame_border : Godot::ColorRect
    getter icon_frame_bg : Godot::ColorRect
    getter icon_rect : Godot::TextureRect
    getter badge_label : Godot::Label
    getter name_label : Godot::Label
    getter mid_rule : Godot::ColorRect
    getter desc_label : Godot::Label
    getter page_num_label : Godot::Label
    property rendered_item_id : String = ""
    property rendered_discovered : Bool = false

    def initialize(
      @viewport : Godot::SubViewport,
      @frame_border : Godot::ColorRect,
      @bg_rect : Godot::ColorRect,
      @section_header_label : Godot::Label,
      @top_rule : Godot::ColorRect,
      @icon_frame_border : Godot::ColorRect,
      @icon_frame_bg : Godot::ColorRect,
      @icon_rect : Godot::TextureRect,
      @badge_label : Godot::Label,
      @name_label : Godot::Label,
      @mid_rule : Godot::ColorRect,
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
  property plant_list_override : PlantList? = nil

  @target_turn_progress : Float32 = 0.0_f32
  @animating_turn : Bool = false
  BOOK_SFX_BASE_VOLUME_DB = -9.5_f32
  BOOK_SFX_FADE_IN_SEC    =  0.035_f32
  BOOK_SFX_FADE_OUT_SEC   =  0.12_f32

  getter? book_sfx_playing : Bool = false
  getter book_sfx_gain : Float32 = 0.0_f32
  getter current_book_sfx_path : String = ""
  getter book_sfx_starts : Int32 = 0
  getter total_turns_committed : Int32 = 0

  @committing_turn : Bool = false
  @drag_velocity : Float32 = 0.0_f32
  @drag_accumulated_px : Float32 = 0.0_f32
  @drag_pixels_for_full_turn : Float32 = 220.0_f32
  @book_sfx_player : Godot::AudioStreamPlayer? = nil
  @book_sfx_hold_timer : Float32 = 0.0_f32
  @book_sfx_target_gain : Float32 = 0.0_f32
  @book_sfx_elapsed : Float32 = 0.0_f32
  @book_sfx_duration : Float32 = 1.8_f32
  @book_sfx_last_clip_idx : Int32 = -1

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

  @current_page_size : Vector2 = Vector2.new(257.0_f32, 352.0_f32)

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

  def active_plant_list : PlantList
    @plant_list_override || PlantList.load_master
  end

  def catalog_specs : ::Array(Alchemy::IngredientSpec)
    list = active_ingredient_list
    list.ensure_defaults_if_empty!
    list.ingredients.map(&.to_spec)
  end

  def catalog_plant_specs : ::Array(Alchemy::PlantSpec)
    plist = active_plant_list
    plist.ensure_defaults_if_empty!
    plist.plants.map(&.to_spec)
  end

  # Builds the ordered 4-section compendium page list:
  #   1. Seeds Cover Page + Seed entries
  #   2. Ingredients Cover Page + Raw Ingredient entries
  #   3. Pastes Cover Page + Paste entries
  #   4. Potions Cover Page + Potion entries
  def book_entries : ::Array(Alchemy::BookPageEntry)
    entries = [] of Alchemy::BookPageEntry

    plant_specs = catalog_plant_specs
    ing_specs = catalog_specs

    raw_ingredients = [] of Alchemy::IngredientSpec
    pastes = [] of Alchemy::IngredientSpec
    potions = [] of Alchemy::IngredientSpec

    ing_specs.each do |spec|
      if spec.potion?
        potions << spec
      elsif Alchemy.paste_ingredient_id?(spec.id)
        pastes << spec
      else
        raw_ingredients << spec
      end
    end

    # Section I — Seeds
    entries << Alchemy::BookPageEntry.new(is_cover: true, section: Alchemy::BookSection::Seeds)
    plant_specs.each do |pspec|
      next if pspec.seed_id.strip.empty?
      seed_badge = pspec.regrows_after_harvest ? "Perennial Seed · Yields x#{pspec.yield_count}" : "Single-Harvest Seed · Yields x#{pspec.yield_count}"
      entries << Alchemy::BookPageEntry.new(
        is_cover: false,
        section: Alchemy::BookSection::Seeds,
        item_id: pspec.seed_id,
        display_name: pspec.seed_display_name,
        badge: seed_badge,
        description: pspec.description,
        color: pspec.seed_color
      )
    end

    # Section II — Ingredients
    entries << Alchemy::BookPageEntry.new(is_cover: true, section: Alchemy::BookSection::Ingredients)
    raw_ingredients.each do |spec|
      entries << Alchemy::BookPageEntry.new(
        is_cover: false,
        section: Alchemy::BookSection::Ingredients,
        item_id: spec.id,
        display_name: spec.display_name,
        badge: "Raw Ingredient",
        description: spec.description,
        color: spec.color
      )
    end

    # Section III — Pastes
    entries << Alchemy::BookPageEntry.new(is_cover: true, section: Alchemy::BookSection::Pastes)
    pastes.each do |spec|
      entries << Alchemy::BookPageEntry.new(
        is_cover: false,
        section: Alchemy::BookSection::Pastes,
        item_id: spec.id,
        display_name: spec.display_name,
        badge: "Herbal Paste",
        description: spec.description,
        color: spec.color
      )
    end

    # Section IV — Potions
    entries << Alchemy::BookPageEntry.new(is_cover: true, section: Alchemy::BookSection::Potions)
    potions.each do |spec|
      potion_badge = if spec.id.starts_with?("essence_of_")
                       "Distilled Essence Potion"
                     elsif spec.id == "failed_brew"
                       "Inert Mishap Brew"
                     else
                       "Alchemical Potion"
                     end
      entries << Alchemy::BookPageEntry.new(
        is_cover: false,
        section: Alchemy::BookSection::Potions,
        item_id: spec.id,
        display_name: spec.display_name,
        badge: potion_badge,
        description: spec.description,
        color: spec.color
      )
    end

    entries
  end

  def find_cover_page_index(section : Alchemy::BookSection) : Int32?
    book_entries.index { |e| e.is_cover && e.section == section }
  end

  def find_page_index_for_item(item_id : String) : Int32?
    clean = Alchemy.normalize_ingredient_id(item_id)
    return nil if clean.empty?
    book_entries.index { |e| !e.is_cover && e.item_id == clean }
  end

  def section_item_counts(section : Alchemy::BookSection) : NamedTuple(discovered: Int32, total: Int32)
    j = active_journal
    total = 0
    disc = 0
    book_entries.each do |e|
      next if e.is_cover || e.section != section
      total += 1
      disc += 1 if j.discovered?(e.item_id)
    end
    {discovered: disc, total: total}
  end

  def jump_to_section!(section : Alchemy::BookSection) : Bool
    if idx = find_cover_page_index(section)
      @spread_index = (idx // 2).clamp(0, max_spread_index)
      cancel_turn_immediately!
      refresh_spread_pages! if @is_open
      true
    else
      false
    end
  end

  def total_pages : Int32
    Math.max(2, ((book_entries.size + 1) // 2) * 2)
  end

  def max_spread_index : Int32
    Math.max(0, (total_pages // 2) - 1)
  end

  # Returns structured display metadata for `page_idx` (`0`-based) so both headless
  # specs and `SubViewport` page renderers share identical formatting.
  def page_display_data(page_idx : Int32) : NamedTuple(
    has_item: Bool,
    is_cover: Bool,
    section: Alchemy::BookSection,
    item_id: String,
    title: String,
    badge: String,
    description: String,
    discovered: Bool,
  )
    entries = book_entries
    if page_idx < 0 || page_idx >= entries.size
      return {
        has_item:    false,
        is_cover:    false,
        section:     Alchemy::BookSection::Potions,
        item_id:     "",
        title:       "",
        badge:       "",
        description: "",
        discovered:  false,
      }
    end

    entry = entries[page_idx]
    if entry.is_cover
      counts = section_item_counts(entry.section)
      cover_desc = "#{entry.section.subtitle}\n\n#{entry.section.epigraph}\n\nDiscovered: #{counts[:discovered]} / #{counts[:total]}"
      return {
        has_item:    true,
        is_cover:    true,
        section:     entry.section,
        item_id:     "",
        title:       entry.section.title,
        badge:       entry.section.chapter_label,
        description: cover_desc,
        discovered:  true,
      }
    end

    disc = active_journal.discovered?(entry.item_id)
    if disc
      clean_desc = entry.description.strip
      desc = clean_desc.empty? ? "Recorded alchemical specimen." : clean_desc
      {
        has_item:    true,
        is_cover:    false,
        section:     entry.section,
        item_id:     entry.item_id,
        title:       entry.display_name,
        badge:       entry.badge,
        description: desc,
        discovered:  true,
      }
    else
      {
        has_item:    true,
        is_cover:    false,
        section:     entry.section,
        item_id:     entry.item_id,
        title:       UNDISCOVERED_TITLE,
        badge:       "Unrecorded Entry",
        description: UNDISCOVERED_DESC,
        discovered:  false,
      }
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

  def _exit_tree : Void
    stop_book_sfx_immediately!
  end

  def open_for_hand!(side : Alchemy::HandSide, vp_sz : Vector2 = current_viewport_size) : Void
    @held_side = side
    @is_open = true
    @spread_index = @spread_index.clamp(0, max_spread_index)
    cancel_turn_immediately!
    trigger_book_handling_burst!(hold_sec: 0.24_f32, target_gain: 0.88_f32, pitch_min: 0.97_f32, pitch_max: 1.04_f32, restart_clip: true)
    if !@pointer.null? && alive?
      build_book_ui! if @book_frame.nil?
      layout_book_in_bottom_quarter!(vp_sz)
      refresh_spread_pages!
      set_visible(true)
    end
  end

  def close! : Void
    was_open = @is_open
    @is_open = false
    @is_dragging_turn = false
    cancel_turn_immediately!
    if was_open
      trigger_book_handling_burst!(hold_sec: 0.20_f32, target_gain: 0.80_f32, pitch_min: 0.90_f32, pitch_max: 0.96_f32, restart_clip: true)
    end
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
    @drag_accumulated_px = 0.0_f32
    true
  end

  # Animates a smooth deformable page-curl turn (`+1` forward, `-1` backward, or `0` auto-pick)
  # when the player taps the page-flip key (`R` / `Tab`) without dragging the mouse.
  def trigger_quick_page_flip!(direction : Int32 = 0) : Bool
    return false unless @is_open
    if @animating_turn && @committing_turn
      commit_active_turn!
    elsif @animating_turn
      cancel_turn_immediately!
    end

    dir = if direction != 0
            direction > 0 ? 1 : -1
          elsif @spread_index < max_spread_index
            1
          elsif @spread_index > 0
            -1
          else
            0
          end
    return false if dir == 0
    return false if (dir == 1 && @spread_index >= max_spread_index) || (dir == -1 && @spread_index <= 0)

    @turn_direction = dir
    @turn_progress = 0.06_f32
    @target_turn_progress = 1.0_f32
    @committing_turn = true
    @animating_turn = true
    notify_page_curl_motion!(0.08_f32)
    refresh_spread_pages!
    true
  end

  # Feeds horizontal mouse motion `dx` while the hand's Secondary Use key (`TAB` / `R`) is held:
  # - Dragging left (`dx < 0`) curls the right page forward toward `spread_index + 1`.
  # - Dragging right (`dx > 0`) curls the left page backward toward `spread_index - 1`.
  def feed_page_turn_drag!(dx : Float32) : Void
    return unless @is_open && @is_dragging_turn && dx.finite?
    @drag_accumulated_px += dx.abs
    span = Math.max(@drag_pixels_for_full_turn, 60.0_f32)
    delta_norm = dx / span

    if @turn_direction == 0
      if dx < -0.5_f32 && @spread_index < max_spread_index
        @turn_direction = 1
        @turn_progress = (-delta_norm).clamp(0.005_f32, 0.995_f32)
        @drag_velocity = -delta_norm * 30.0_f32
        notify_page_curl_motion!(delta_norm.abs) if dx <= -2.0_f32
        refresh_spread_pages!
      elsif dx > 0.5_f32 && @spread_index > 0
        @turn_direction = -1
        @turn_progress = delta_norm.clamp(0.005_f32, 0.995_f32)
        @drag_velocity = delta_norm * 30.0_f32
        notify_page_curl_motion!(delta_norm.abs) if dx >= 2.0_f32
        refresh_spread_pages!
      end
      return
    end

    signed_step = @turn_direction == 1 ? -delta_norm : delta_norm
    @drag_velocity = @drag_velocity * 0.5_f32 + signed_step * 30.0_f32
    next_prog = @turn_progress + signed_step
    if signed_step.abs >= 0.010_f32
      notify_page_curl_motion!(signed_step.abs)
    end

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

  def end_page_turn_drag!(allow_quick_tap_flip : Bool = false) : Void
    return unless @is_dragging_turn
    @is_dragging_turn = false
    if @turn_direction == 0
      if allow_quick_tap_flip && @drag_accumulated_px < 6.0_f32
        trigger_quick_page_flip!
      end
      return
    end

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
    return if Godot.editor_hint?
    dt = delta.to_f32
    return if dt <= 0.0_f32
    if @is_open
      layout_book_in_bottom_quarter!(current_viewport_size)
      step_turn!(dt)
    end
    step_book_sfx!(dt)
  end

  def step_turn!(dt : Float32) : Void
    return unless @animating_turn && dt > 0.0_f32
    # Keep a soft paper-settle tail alive ONLY while the page is still animating flat,
    # never starting a second overlapping voice.
    if @book_sfx_playing
      @book_sfx_hold_timer = Math.max(@book_sfx_hold_timer, 0.045_f32)
      @book_sfx_target_gain = Math.max(@book_sfx_target_gain * 0.95_f32, 0.48_f32)
    end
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
    turned = false
    if @turn_direction == 1 && @spread_index < max_spread_index
      @spread_index += 1
      turned = true
    elsif @turn_direction == -1 && @spread_index > 0
      @spread_index -= 1
      turned = true
    end
    if turned
      @total_turns_committed += 1
      if @book_sfx_playing
        # Trim any remaining hold so the rustle fades out crisply as soon as the page lands flat!
        @book_sfx_hold_timer = Math.min(@book_sfx_hold_timer, 0.04_f32)
      else
        # Single-frame instant flick commit: play one brief ~0.16s page swish and fade down quickly
        trigger_book_handling_burst!(hold_sec: 0.16_f32, target_gain: 0.72_f32, pitch_min: 1.03_f32, pitch_max: 1.10_f32, restart_clip: false)
      end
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

  private def notify_page_curl_motion!(step_norm : Float32) : Void
    vigor = (step_norm * 10.0_f32).clamp(0.0_f32, 1.0_f32)
    gain = (0.42_f32 + 0.42_f32 * vigor).clamp(0.42_f32, 0.84_f32)
    trigger_book_handling_burst!(
      hold_sec: 0.085_f32,
      target_gain: gain,
      pitch_min: 1.02_f32,
      pitch_max: 1.09_f32,
      restart_clip: false
    )
  end

  def stop_book_sfx_immediately! : Void
    @book_sfx_playing = false
    @book_sfx_gain = 0.0_f32
    @book_sfx_target_gain = 0.0_f32
    @book_sfx_hold_timer = 0.0_f32
    if (sp = @book_sfx_player) && !sp.pointer.null? && sp.alive? && sp.is_playing
      sp.stop
    end
  end

  def step_book_sfx!(dt : Float32) : Void
    return if dt <= 0.0_f32
    return unless @book_sfx_playing || @book_sfx_hold_timer > 0.0_f32 || @book_sfx_gain > 0.0_f32
    clamped_dt = Math.min(dt, 0.10_f32)

    if @book_sfx_hold_timer > 0.0_f32
      @book_sfx_hold_timer = Math.max(0.0_f32, @book_sfx_hold_timer - clamped_dt)
      fade_in = Math.max(BOOK_SFX_FADE_IN_SEC, 0.008_f32)
      if @book_sfx_gain < @book_sfx_target_gain
        @book_sfx_gain = Math.min(@book_sfx_target_gain, @book_sfx_gain + clamped_dt / fade_in)
      else
        blend = (1.0_f32 - Math.exp(-12.0_f32 * clamped_dt)).to_f32.clamp(0.0_f32, 1.0_f32)
        @book_sfx_gain = @book_sfx_gain + (@book_sfx_target_gain - @book_sfx_gain) * blend
      end

      if @book_sfx_playing
        @book_sfx_elapsed += clamped_dt
        if @book_sfx_elapsed >= @book_sfx_duration - 0.05_f32
          start_book_sfx_stream!(1.02_f32, 1.09_f32)
        end
      end
      sync_book_sfx_player_volume!
    else
      fade_out = Math.max(BOOK_SFX_FADE_OUT_SEC, 0.02_f32)
      @book_sfx_gain = Math.max(0.0_f32, @book_sfx_gain - clamped_dt / fade_out)
      if @book_sfx_gain <= 0.005_f32
        stop_book_sfx_immediately!
      else
        sync_book_sfx_player_volume!
      end
    end
  end

  private def trigger_book_handling_burst!(
    hold_sec : Float32,
    target_gain : Float32,
    pitch_min : Float32,
    pitch_max : Float32,
    restart_clip : Bool,
  ) : Void
    @book_sfx_hold_timer = Math.max(@book_sfx_hold_timer, hold_sec)
    @book_sfx_target_gain = restart_clip ? target_gain : Math.max(@book_sfx_target_gain * 0.85_f32, target_gain)

    if !@book_sfx_playing || restart_clip
      @book_sfx_gain = Math.max(@book_sfx_gain, target_gain * 0.55_f32)
      start_book_sfx_stream!(pitch_min, pitch_max)
    end
    sync_book_sfx_player_volume!
  end

  private def ensure_book_sfx_player! : Godot::AudioStreamPlayer?
    return nil if @pointer.null? || !alive? || !Godot::Bridge.init_done? || Godot.editor_hint?
    if (existing = @book_sfx_player) && !existing.pointer.null? && existing.alive?
      return existing
    end
    GameSettings.ensure_audio_buses!
    sp = Godot.create(Godot::AudioStreamPlayer)
    sp.set_name("BookHandlingVoice")
    sp.set_bus(GameSettings::SFX_BUS)
    add_child(sp)
    @book_sfx_player = sp
    sp
  end

  private def start_book_sfx_stream!(pitch_min : Float32, pitch_max : Float32) : Void
    paths = Audio.sfx_paths_for(Audio::SfxBank::BookHandled)
    return if paths.empty?
    idx = Audio.pick_non_repeating_index(paths.size, @book_sfx_last_clip_idx)
    return if idx < 0
    @book_sfx_last_clip_idx = idx
    chosen_path = paths[idx]

    @current_book_sfx_path = chosen_path
    @book_sfx_playing = true
    @book_sfx_elapsed = 0.0_f32
    @book_sfx_duration = 1.8_f32
    @book_sfx_starts += 1

    lo = Math.min(pitch_min, pitch_max)
    hi = Math.max(pitch_min, pitch_max)
    pitch = (lo + (hi - lo) * rand.to_f32).clamp(0.75_f32, 1.35_f32)

    if sp = ensure_book_sfx_player!
      if stream = Audio.load_sfx_stream(chosen_path)
        len = (stream.get_length.to_f32 rescue 0.0_f32)
        @book_sfx_duration = len if len.finite? && len > 0.25_f32
        start_off = @book_sfx_duration > 1.4_f32 ? (rand.to_f32 * 0.20_f32) : 0.0_f32
        @book_sfx_elapsed = start_off

        sp.stop if sp.is_playing
        sp.set_bus(GameSettings::SFX_BUS)
        sp.set_stream(stream)
        sp.set_pitch_scale(pitch.to_f64)
        sp.set_volume_db(book_gain_to_db(@book_sfx_gain).to_f64)
        sp.play(start_off.to_f64) if sp.is_inside_tree
      end
    end
  end

  private def book_gain_to_db(gain : Float32) : Float32
    g = gain.clamp(0.0_f32, 1.2_f32)
    return -60.0_f32 if g <= 0.002_f32
    offset_db = (20.0_f64 * Math.log10(g.to_f64)).to_f32
    (BOOK_SFX_BASE_VOLUME_DB + offset_db).clamp(-60.0_f32, 6.0_f32)
  end

  private def sync_book_sfx_player_volume! : Void
    if (sp = @book_sfx_player) && !sp.pointer.null? && sp.alive? && sp.is_playing
      sp.set_volume_db(book_gain_to_db(@book_sfx_gain).to_f64)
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

  # Positions the tall portrait two-page book spread (~58% screen height, >100% larger
  # than the old strip), docked left when held in Left Hand and right when held in Right Hand.
  def layout_book_in_bottom_quarter!(vp_sz : Vector2) : Rect2
    cover_pad = BOOK_COVER_PAD
    aspect = PAGE_VP_WIDTH.to_f32 / PAGE_VP_HEIGHT.to_f32

    book_h = (vp_sz.y * 0.58_f32).clamp(340.0_f32, 840.0_f32)
    page_h = book_h - cover_pad * 2.0_f32
    page_w = (page_h * aspect).round
    book_w = page_w * 2.0_f32 + cover_pad * 2.0_f32

    max_book_w = Math.max(320.0_f32, vp_sz.x - 40.0_f32)
    if book_w > max_book_w
      page_w = ((max_book_w - cover_pad * 2.0_f32) * 0.5_f32).floor
      page_h = (page_w / aspect).round
      book_w = page_w * 2.0_f32 + cover_pad * 2.0_f32
      book_h = page_h + cover_pad * 2.0_f32
    end

    margin_x = 24.0_f32
    margin_bottom = 12.0_f32
    bx = @held_side == Alchemy::HandSide::Left ? margin_x : (vp_sz.x - book_w - margin_x)
    by = vp_sz.y - book_h - margin_bottom

    @current_page_size = Vector2.new(page_w, page_h)
    @drag_pixels_for_full_turn = (page_w * 0.85_f32).clamp(160.0_f32, 230.0_f32)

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
      sp.set_position(Vector2.new(cover_pad + page_w - 4.0_f32, cover_pad - 3.0_f32))
      sp.set_size(Vector2.new(8.0_f32, page_h + 6.0_f32))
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
        # Wide AABB vertex footprint `[-960..960] x [-160..960]` so 2D frustum culling
        # never clips the larger portrait shader-deformed curl on either side of the spine!
        st.add_vertex(Vector3.new((u * 2.0_f32 - 1.0_f32) * 960.0_f32, -160.0_f32 + v * 1120.0_f32, 0.0_f32))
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

    # Warm parchment outer edge + inner double-rule decorative frame
    outer_border = Godot.create(Godot::ColorRect)
    outer_border.set_position(Vector2.zero)
    outer_border.set_size(Vector2.new(pw, ph))
    outer_border.set_color(Color.new(0.77_f32, 0.70_f32, 0.57_f32, 1.0_f32))
    vp.add_child(outer_border)

    margin_vellum = Godot.create(Godot::ColorRect)
    margin_vellum.set_position(Vector2.new(4.0_f32, 4.0_f32))
    margin_vellum.set_size(Vector2.new(pw - 8.0_f32, ph - 8.0_f32))
    margin_vellum.set_color(Color.new(0.91_f32, 0.87_f32, 0.77_f32, 1.0_f32))
    vp.add_child(margin_vellum)

    frame_border = Godot.create(Godot::ColorRect)
    frame_border.set_name("PageFrameBorder")
    frame_border.set_position(Vector2.new(12.0_f32, 12.0_f32))
    frame_border.set_size(Vector2.new(pw - 24.0_f32, ph - 24.0_f32))
    frame_border.set_color(Color.new(0.58_f32, 0.49_f32, 0.37_f32, 0.85_f32))
    vp.add_child(frame_border)

    bg = Godot.create(Godot::ColorRect)
    bg.set_name("PageBg")
    bg.set_position(Vector2.new(14.0_f32, 14.0_f32))
    bg.set_size(Vector2.new(pw - 28.0_f32, ph - 28.0_f32))
    bg.set_color(Color.new(0.94_f32, 0.90_f32, 0.81_f32, 1.0_f32))
    vp.add_child(bg)

    sec_hdr = Godot.create(Godot::Label)
    sec_hdr.set_name("SectionHeader")
    sec_hdr.set_position(Vector2.new(26.0_f32, 22.0_f32))
    sec_hdr.set_size(Vector2.new(pw - 52.0_f32, 24.0_f32))
    sec_hdr.call("set_horizontal_alignment", 1_i64)
    sec_hdr.call("set_vertical_alignment", 1_i64)
    sec_hdr.call("add_theme_font_size_override", "font_size", 13_i64)
    vp.add_child(sec_hdr)

    top_rule = Godot.create(Godot::ColorRect)
    top_rule.set_name("TopRule")
    top_rule.set_position(Vector2.new(28.0_f32, 50.0_f32))
    top_rule.set_size(Vector2.new(pw - 56.0_f32, 2.0_f32))
    top_rule.set_color(Color.new(0.68_f32, 0.60_f32, 0.47_f32, 0.80_f32))
    vp.add_child(top_rule)

    plate_size = 152.0_f32
    plate_x = ((pw - plate_size) * 0.5_f32).round
    plate_y = 64.0_f32

    icon_frame_border = Godot.create(Godot::ColorRect)
    icon_frame_border.set_name("IconFrameBorder")
    icon_frame_border.set_position(Vector2.new(plate_x, plate_y))
    icon_frame_border.set_size(Vector2.new(plate_size, plate_size))
    icon_frame_border.set_color(Color.new(0.60_f32, 0.52_f32, 0.40_f32, 0.85_f32))
    vp.add_child(icon_frame_border)

    icon_frame_bg = Godot.create(Godot::ColorRect)
    icon_frame_bg.set_name("IconFrameBg")
    icon_frame_bg.set_position(Vector2.new(plate_x + 2.0_f32, plate_y + 2.0_f32))
    icon_frame_bg.set_size(Vector2.new(plate_size - 4.0_f32, plate_size - 4.0_f32))
    icon_frame_bg.set_color(Color.new(0.89_f32, 0.84_f32, 0.73_f32, 1.0_f32))
    vp.add_child(icon_frame_bg)

    icon = Godot.create(Godot::TextureRect)
    icon.set_name("ItemIcon")
    icon.set_position(Vector2.new(plate_x + 12.0_f32, plate_y + 12.0_f32))
    icon.set_size(Vector2.new(128.0_f32, 128.0_f32))
    icon.call("set_expand_mode", 1_i64)
    icon.call("set_stretch_mode", 5_i64)
    icon.call("set_texture_filter", 1_i64) # Nearest-neighbor pixel art crispness
    vp.add_child(icon)

    badge_lbl = Godot.create(Godot::Label)
    badge_lbl.set_name("CategoryBadge")
    badge_lbl.set_position(Vector2.new(26.0_f32, 224.0_f32))
    badge_lbl.set_size(Vector2.new(pw - 52.0_f32, 22.0_f32))
    badge_lbl.call("set_horizontal_alignment", 1_i64)
    badge_lbl.call("set_vertical_alignment", 1_i64)
    badge_lbl.call("add_theme_font_size_override", "font_size", 13_i64)
    vp.add_child(badge_lbl)

    name_lbl = Godot.create(Godot::Label)
    name_lbl.set_name("ItemName")
    name_lbl.set_position(Vector2.new(24.0_f32, 248.0_f32))
    name_lbl.set_size(Vector2.new(pw - 48.0_f32, 60.0_f32))
    name_lbl.call("set_autowrap_mode", 3_i64) # AUTOWRAP_WORD_SMART
    name_lbl.call("set_horizontal_alignment", 1_i64)
    name_lbl.call("set_vertical_alignment", 1_i64)
    name_lbl.call("add_theme_font_size_override", "font_size", 23_i64)
    vp.add_child(name_lbl)

    mid_rule = Godot.create(Godot::ColorRect)
    mid_rule.set_name("MidRule")
    mid_rule.set_position(Vector2.new(42.0_f32, 314.0_f32))
    mid_rule.set_size(Vector2.new(pw - 84.0_f32, 2.0_f32))
    mid_rule.set_color(Color.new(0.70_f32, 0.62_f32, 0.49_f32, 0.80_f32))
    vp.add_child(mid_rule)

    desc_lbl = Godot.create(Godot::Label)
    desc_lbl.set_name("ItemDescription")
    desc_lbl.set_position(Vector2.new(28.0_f32, 326.0_f32))
    desc_lbl.set_size(Vector2.new(pw - 56.0_f32, 138.0_f32))
    desc_lbl.call("set_autowrap_mode", 3_i64)
    desc_lbl.call("add_theme_font_size_override", "font_size", 16_i64)
    vp.add_child(desc_lbl)

    pnum_lbl = Godot.create(Godot::Label)
    pnum_lbl.set_name("PageNum")
    pnum_lbl.set_position(Vector2.new(26.0_f32, ph - 44.0_f32))
    pnum_lbl.set_size(Vector2.new(pw - 52.0_f32, 22.0_f32))
    pnum_lbl.call("set_horizontal_alignment", 1_i64)
    pnum_lbl.call("add_theme_font_size_override", "font_size", 13_i64)
    pnum_lbl.call("add_theme_color_override", "font_color", Color.new(0.43_f32, 0.37_f32, 0.30_f32, 0.90_f32))
    vp.add_child(pnum_lbl)

    PageRenderSlot.new(
      vp,
      frame_border,
      bg,
      sec_hdr,
      top_rule,
      icon_frame_border,
      icon_frame_bg,
      icon,
      badge_lbl,
      name_lbl,
      mid_rule,
      desc_lbl,
      pnum_lbl
    )
  end

  private def resolve_entry_texture(entry : Alchemy::BookPageEntry) : Godot::Texture2D?
    list = active_ingredient_list
    plist = active_plant_list

    if entry.is_cover
      return case entry.section
      when Alchemy::BookSection::Seeds
        plist.find_by_seed_id("greenleaf_seed").try(&.effective_seed_texture) ||
          Alchemy.load_default_seed_texture_for("greenleaf_seed") ||
          Alchemy.load_default_vine_texture(2) ||
          Alchemy::PlaceholderTextures.for_color("cover_seeds", entry.section.accent_color, 32)
      when Alchemy::BookSection::Ingredients
        list.find("greenleaf").try(&.effective_icon_texture) ||
          Alchemy.load_default_texture_for("greenleaf") ||
          Alchemy::PlaceholderTextures.for_color("cover_ingredients", entry.section.accent_color, 32)
      when Alchemy::BookSection::Pastes
        list.find("greenleaf_paste").try(&.effective_icon_texture) ||
          Alchemy.load_default_texture_for("greenleaf_paste") ||
          Alchemy::PlaceholderTextures.for_color("cover_pastes", entry.section.accent_color, 32)
      else
        list.find("essence_of_hell").try(&.effective_icon_texture) ||
          list.find("potion_of_the_third_eye").try(&.effective_icon_texture) ||
          list.find("basic_salve").try(&.effective_icon_texture) ||
          Alchemy::PlaceholderTextures.for_color("cover_potions", entry.section.accent_color, 32)
      end
    end

    if entry.section == Alchemy::BookSection::Seeds
      return plist.find_by_seed_id(entry.item_id).try(&.effective_seed_texture) ||
             Alchemy.load_default_seed_texture_for(entry.item_id) ||
             Alchemy::PlaceholderTextures.for_color(entry.item_id, entry.color, 32)
    end

    ing_def = list.find(entry.item_id)
    ing_spec = list.find_spec(entry.item_id)
    ing_def.try(&.effective_icon_texture) ||
      (ing_spec.try(&.flask_profile).try { |prof| Alchemy::PotionFlasks.composite_icon_texture(prof, entry.color, ing_spec.not_nil!.flask_fill) }) ||
      Alchemy.load_default_texture_for(entry.item_id) ||
      Alchemy::PlaceholderTextures.for_color(entry.item_id, entry.color, 32)
  end

  private def populate_page_slot!(slot_opt : PageRenderSlot?, page_idx : Int32) : Void
    return unless slot = slot_opt
    entries = book_entries
    data = page_display_data(page_idx)

    unless data[:has_item]
      slot.rendered_item_id = ""
      slot.rendered_discovered = false
      slot.bg_rect.set_color(Color.new(0.92_f32, 0.88_f32, 0.79_f32, 1.0_f32))
      slot.frame_border.set_color(Color.new(0.68_f32, 0.60_f32, 0.48_f32, 0.60_f32))
      slot.section_header_label.set_text("")
      slot.top_rule.set_visible(false)
      slot.icon_frame_border.set_visible(false)
      slot.icon_frame_bg.set_visible(false)
      slot.icon_rect.set_visible(false)
      slot.badge_label.set_text("")
      slot.name_label.set_text("")
      slot.mid_rule.set_visible(false)
      slot.desc_label.set_text("")
      slot.page_num_label.set_text(page_idx >= 0 ? "- #{page_idx + 1} -" : "")
      return
    end

    entry = entries[page_idx]
    tex = resolve_entry_texture(entry)
    accent = entry.section.accent_color

    slot.top_rule.set_visible(true)
    slot.icon_frame_border.set_visible(true)
    slot.icon_frame_bg.set_visible(true)
    slot.icon_rect.set_visible(true)
    slot.icon_rect.set_texture(tex) if tex
    slot.mid_rule.set_visible(true)
    slot.page_num_label.set_text("- #{page_idx + 1} -")

    if data[:is_cover]
      slot.rendered_item_id = "cover_#{entry.section.title.downcase}"
      slot.rendered_discovered = true

      slot.bg_rect.set_color(Color.new(0.95_f32, 0.91_f32, 0.81_f32, 1.0_f32))
      slot.frame_border.set_color(accent)
      slot.top_rule.set_color(accent)
      slot.mid_rule.set_color(accent)
      slot.icon_frame_border.set_color(accent)
      slot.icon_frame_bg.set_color(Color.new(0.90_f32, 0.85_f32, 0.73_f32, 1.0_f32))
      slot.icon_rect.set_self_modulate(Color.new(1.0_f32, 1.0_f32, 1.0_f32, 1.0_f32))

      slot.section_header_label.set_text("—  POTIONOMICON COMPENDIUM  —")
      slot.section_header_label.call("add_theme_color_override", "font_color", accent)

      slot.badge_label.set_text(entry.section.chapter_label)
      slot.badge_label.call("add_theme_color_override", "font_color", accent)

      slot.name_label.call("add_theme_font_size_override", "font_size", 30_i64)
      slot.name_label.set_text(entry.section.cover_heading)
      slot.name_label.call("add_theme_color_override", "font_color", Color.new(0.15_f32, 0.11_f32, 0.09_f32, 1.0_f32))

      slot.desc_label.call("set_horizontal_alignment", 1_i64)
      slot.desc_label.set_text(data[:description])
      slot.desc_label.call("add_theme_color_override", "font_color", Color.new(0.24_f32, 0.19_f32, 0.15_f32, 1.0_f32))
      return
    end

    slot.rendered_item_id = data[:item_id]
    slot.rendered_discovered = data[:discovered]
    slot.section_header_label.set_text(entry.section.running_header)
    slot.badge_label.set_text(data[:badge])
    slot.name_label.call("add_theme_font_size_override", "font_size", 23_i64)
    slot.name_label.set_text(data[:title])
    slot.desc_label.call("set_horizontal_alignment", 0_i64)
    slot.desc_label.set_text(data[:description])

    if data[:discovered]
      slot.bg_rect.set_color(Color.new(0.94_f32, 0.90_f32, 0.81_f32, 1.0_f32))
      slot.frame_border.set_color(Color.new(0.58_f32, 0.49_f32, 0.37_f32, 0.85_f32))
      slot.top_rule.set_color(Color.new(0.68_f32, 0.60_f32, 0.47_f32, 0.80_f32))
      slot.mid_rule.set_color(Color.new(0.68_f32, 0.60_f32, 0.47_f32, 0.80_f32))
      slot.icon_frame_border.set_color(accent)
      slot.icon_frame_bg.set_color(Color.new(0.89_f32, 0.84_f32, 0.73_f32, 1.0_f32))
      slot.icon_rect.set_self_modulate(Color.new(1.0_f32, 1.0_f32, 1.0_f32, 1.0_f32))
      slot.section_header_label.call("add_theme_color_override", "font_color", accent)
      slot.badge_label.call("add_theme_color_override", "font_color", accent)
      slot.name_label.call("add_theme_color_override", "font_color", Color.new(0.15_f32, 0.11_f32, 0.09_f32, 1.0_f32))
      slot.desc_label.call("add_theme_color_override", "font_color", Color.new(0.25_f32, 0.20_f32, 0.16_f32, 1.0_f32))
    else
      # Greyed-out page tone, dark greyed silhouette icon, and muted grey redacted text
      muted_rule = Color.new(0.62_f32, 0.61_f32, 0.59_f32, 0.75_f32)
      slot.bg_rect.set_color(Color.new(0.84_f32, 0.83_f32, 0.81_f32, 1.0_f32))
      slot.frame_border.set_color(muted_rule)
      slot.top_rule.set_color(muted_rule)
      slot.mid_rule.set_color(muted_rule)
      slot.icon_frame_border.set_color(muted_rule)
      slot.icon_frame_bg.set_color(Color.new(0.79_f32, 0.78_f32, 0.76_f32, 1.0_f32))
      slot.icon_rect.set_self_modulate(Color.new(0.22_f32, 0.22_f32, 0.25_f32, 0.48_f32))
      slot.section_header_label.call("add_theme_color_override", "font_color", Color.new(0.45_f32, 0.44_f32, 0.43_f32, 0.85_f32))
      slot.badge_label.call("add_theme_color_override", "font_color", Color.new(0.48_f32, 0.47_f32, 0.46_f32, 0.85_f32))
      slot.name_label.call("add_theme_color_override", "font_color", Color.new(0.45_f32, 0.44_f32, 0.43_f32, 0.92_f32))
      slot.desc_label.call("add_theme_color_override", "font_color", Color.new(0.49_f32, 0.48_f32, 0.47_f32, 0.85_f32))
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
        cover_pad = BOOK_COVER_PAD
        fold_x = if @turn_direction == 1
                   cover_pad + pw + pw * (1.0_f32 - @turn_progress) - 22.0_f32
                 else
                   cover_pad + pw * @turn_progress - 22.0_f32
                 end
        sh.set_position(Vector2.new(fold_x.clamp(cover_pad, cover_pad + pw * 2.0_f32 - 44.0_f32), cover_pad))
        sh.set_size(Vector2.new(44.0_f32, ph))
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
