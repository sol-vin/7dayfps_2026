# ==============================================================================
# PlayerHands — Dual-Hand Pickup, Charge-to-Throw, Q/E Use & Drag-to-Orb HUD
# ==============================================================================
# Controls:
# - Left Click  (`LMB`): Pick up aimed world item into Left Hand (or interact if
#                        aiming at a world button/interactable); if holding an
#                        item in Left Hand, tap to drop or hold to charge throw!
# - Right Click (`RMB`): Pick up aimed world item into Right Hand (or interact);
#                        if holding an item in Right Hand, tap to drop or hold
#                        to charge throw!
# - `Q` (`use_left`)   : Hold to Use Left Hand item (shake Potion Orb, or drag
#                        held ingredient across screen onto Right Hand's Orb).
# - `E` (`use_right`)  : Hold to Use Right Hand item (shake Potion Orb, or drag
#                        held ingredient across screen onto Left Hand's Orb).
# - `TAB` (`use_secondary_left`) : Secondary Use Left Hand (dump Potion Orb).
# - `R`   (`use_secondary_right`): Secondary Use Right Hand (dump Potion Orb).

module Alchemy
  enum HeldItemKind : Int64
    Empty        = 0
    Orb          = 1
    Ingredient   = 2
    Potionomicon = 3
    Seed         = 4
    DemonOrb     = 5
  end

  struct TutorialGatePolicy
    property active : Bool = false
    property allow_left_pickup : Bool = true
    property allow_left_throw : Bool = true
    property allow_right_pickup_ingredient : Bool = true
    property allow_right_pickup_potionomicon : Bool = true
    property allow_right_pickup_other : Bool = true
    property allow_right_throw : Bool = true
    property allow_smart_book_swap : Bool = false
    property allow_use_left : Bool = true
    property allow_use_right : Bool = true
    property allow_secondary_left : Bool = true
    property allow_secondary_right : Bool = true

    def self.unrestricted : TutorialGatePolicy
      new
    end

    def self.all_locked : TutorialGatePolicy
      p = new
      p.active = true
      p.allow_left_pickup = false
      p.allow_left_throw = false
      p.allow_right_pickup_ingredient = false
      p.allow_right_pickup_potionomicon = false
      p.allow_right_pickup_other = false
      p.allow_right_throw = false
      p.allow_smart_book_swap = false
      p.allow_use_left = false
      p.allow_use_right = false
      p.allow_secondary_left = false
      p.allow_secondary_right = false
      p
    end
  end

  class HandSlot
    ICON_SIZE = 120.0_f32
    ICON_HALF =  60.0_f32

    # Default bottom-left / bottom-right `HoldMarker` offsets matching `res://scenes/player_hands.tscn` (`1152x648`)
    DEFAULT_LEFT_MARKER_CORNER_OFFSET  = Godot::Vector2.new(252.0_f32, -114.0_f32)
    DEFAULT_RIGHT_MARKER_CORNER_OFFSET = Godot::Vector2.new(-235.0_f32, -117.0_f32)

    getter side : HandSide
    property kind : HeldItemKind = HeldItemKind::Empty
    property ingredient : IngredientSpec? = nil
    property seed : PlantSpec? = nil
    property orb : PotionOrb? = nil
    property demon_orb : HeldDemonOrb? = nil

    property is_using : Bool = false
    property book_open : Bool = false
    property is_turning_page : Bool = false
    property auto_opened_on_turn_press : Bool = false
    property drag_offset : Godot::Vector2 = Godot::Vector2.zero
    property drag_vel : Godot::Vector2 = Godot::Vector2.zero
    property marker_corner_offset : Godot::Vector2

    property is_charging_throw : Bool = false
    property charge_elapsed : Float32 = 0.0_f32
    property windup_phase : Float32 = 0.0_f32
    property throw_bark_triggered : Bool = false

    property flask_liquid_state : CrShader::Liquid::OrbLiquidState = CrShader::Liquid::OrbLiquidState.new
    property prev_marker_pos : Godot::Vector2 = Godot::Vector2.zero
    property prev_marker_vel : Godot::Vector2 = Godot::Vector2.zero
    property has_prev_marker : Bool = false

    def initialize(@side : HandSide)
      @marker_corner_offset = @side == HandSide::Left ? DEFAULT_LEFT_MARKER_CORNER_OFFSET : DEFAULT_RIGHT_MARKER_CORNER_OFFSET
    end

    def empty? : Bool
      @kind == HeldItemKind::Empty
    end

    def holds_orb? : Bool
      @kind == HeldItemKind::Orb && !@orb.nil?
    end

    def holds_ingredient? : Bool
      @kind == HeldItemKind::Ingredient && !@ingredient.nil?
    end

    def holds_potionomicon? : Bool
      @kind == HeldItemKind::Potionomicon
    end

    def holds_seed? : Bool
      @kind == HeldItemKind::Seed && !@seed.nil?
    end

    def holds_demon_orb? : Bool
      @kind == HeldItemKind::DemonOrb && !@demon_orb.nil?
    end

    def clear_item!(preserve_motion : Bool = false) : Void
      @kind = HeldItemKind::Empty
      @ingredient = nil
      @seed = nil
      @orb = nil
      @demon_orb = nil
      @is_using = false
      @book_open = false
      @is_turning_page = false
      @auto_opened_on_turn_press = false
      unless preserve_motion
        @drag_offset = Godot::Vector2.zero
        @drag_vel = Godot::Vector2.zero
      end
      @is_charging_throw = false
      @charge_elapsed = 0.0_f32
      @windup_phase = 0.0_f32
      @throw_bark_triggered = false
      @prev_marker_vel = Godot::Vector2.zero
      @has_prev_marker = false
    end

    def rest_hold_marker_position(viewport_size : Godot::Vector2) : Godot::Vector2
      x = if @side == HandSide::Left
            @marker_corner_offset.x
          else
            viewport_size.x + @marker_corner_offset.x
          end
      y = viewport_size.y + @marker_corner_offset.y
      Godot::Vector2.new(x, y)
    end

    def resting_card_position(viewport_size : Godot::Vector2) : Godot::Vector2
      m = rest_hold_marker_position(viewport_size)
      Godot::Vector2.new(m.x - ICON_HALF, m.y - ICON_HALF)
    end

    def current_card_center(viewport_size : Godot::Vector2, windup_offset : Godot::Vector2 = Godot::Vector2.zero) : Godot::Vector2
      m = rest_hold_marker_position(viewport_size)
      Godot::Vector2.new(
        m.x + @drag_offset.x + windup_offset.x,
        m.y + @drag_offset.y + windup_offset.y
      )
    end
  end
end

@[Tool]
node PlayerHands < Control do
  POTION_ORB_SCENE_PATH = "res://scenes/potion_orb.tscn"
  AUTHORED_REF_WIDTH    = 1152.0_f32
  AUTHORED_REF_HEIGHT   =  648.0_f32

  signal item_picked_up(hand_side : Int64, item_id : String)
  signal item_thrown(hand_side : Int64, item_id : String, launch_speed : Float64)
  signal ingredient_fed_to_orb(from_hand_side : Int64, ingredient_id : String)
  signal secondary_used(hand_side : Int64, item_id : String)
  signal potion_extracted_to_hand(target_hand_side : Int64, ingredient_id : String)
  signal potion_dumped_at_feet(ingredient_id : String)
  signal potionomicon_toggled(hand_side : Int64, is_open : Bool)
  signal item_discovered(item_id : String, display_name : String)
  signal seed_planted_in_pot(hand_side : Int64, seed_id : String, plant_id : String)
  signal demon_orb_offering_claimed(hand_side : Int64, item_id : String)

  # --- Charge-to-Throw Tuning ---
  @[ExportGroup("Charge to Throw")]
  @[Export(range: 0.02_f32..0.50_f32, step: 0.01_f32)]
  property tap_drop_threshold : Float32 = 0.16_f32

  @[Export(range: 0.25_f32..3.00_f32, step: 0.05_f32)]
  property max_throw_charge_time : Float32 = 1.10_f32

  @[Export(range: 0.5_f32..8.0_f32, step: 0.1_f32)]
  property min_drop_speed : Float32 = 2.2_f32

  @[Export(range: 4.0_f32..35.0_f32, step: 0.5_f32)]
  property max_throw_speed : Float32 = 16.5_f32

  @[Export(range: 0.0_f32..8.0_f32, step: 0.1_f32)]
  property throw_upward_lob : Float32 = 2.4_f32

  @[Export(range: 6.0_f32..30.0_f32, step: 0.5_f32)]
  property drag_return_spring_speed : Float32 = 15.0_f32

  # --- Soft-Origin PivotPoint Kinematics ---
  @[ExportGroup("Pivot Kinematics")]
  @[Export(range: 0.05_f32..0.85_f32, step: 0.01_f32)]
  property pivot_play_radius_ratio : Float32 = 0.25_f32

  @[Export(range: 0.0_f32..0.50_f32, step: 0.01_f32)]
  property pivot_soft_follow : Float32 = 0.15_f32

  @[Export(range: 10.0_f32..80.0_f32, step: 1.0_f32)]
  property max_inward_pivot_deg : Float32 = 48.0_f32

  @[Export(range: 10.0_f32..70.0_f32, step: 1.0_f32)]
  property max_outward_pivot_deg : Float32 = 32.0_f32

  getter left_slot : Alchemy::HandSlot = Alchemy::HandSlot.new(Alchemy::HandSide::Left)
  getter right_slot : Alchemy::HandSlot = Alchemy::HandSlot.new(Alchemy::HandSide::Right)
  getter last_extracted_to_hand_id : String? = nil
  getter last_dumped_at_feet_id : String? = nil
  getter last_dumped_world_item : WorldIngredient? = nil
  getter last_dumped_world_seed : WorldSeed? = nil
  getter last_thrown_world_item : WorldIngredient? = nil
  getter last_thrown_world_seed : WorldSeed? = nil
  getter last_thrown_world_demon_orb : WorldDemonOrb? = nil
  getter last_claimed_demon_item_id : String? = nil
  getter last_discovered_id : String? = nil
  getter discovery_popup : DiscoveryPopup? = nil
  getter potionomicon_overlay : PotionomiconOverlay? = nil
  property journal_override : Alchemy::DiscoveryJournal? = nil
  property aimed_world_demon_orb_override : WorldDemonOrb? = nil
  property tutorial_gate_policy : Alchemy::TutorialGatePolicy = Alchemy::TutorialGatePolicy.unrestricted
  property external_mouse_look_locked : Bool = false
  property tutorial_hand_y_offset : Float32 = 0.0_f32

  def set_external_mouse_look_locked!(locked : Bool) : Void
    @external_mouse_look_locked = locked
    sync_player_mouse_look_suppression!
  end

  def set_tutorial_hand_y_offset!(y_off : Float32) : Void
    @tutorial_hand_y_offset = y_off
    update_hand_and_item_transforms!(Alchemy::HandSide::Left, 0.0_f32)
    update_hand_and_item_transforms!(Alchemy::HandSide::Right, 0.0_f32)
  end

  def can_tutorial_pickup_kind?(side : Alchemy::HandSide, target_kind : Symbol) : Bool
    return true unless @tutorial_gate_policy.active
    if side == Alchemy::HandSide::Left
      return @tutorial_gate_policy.allow_left_pickup
    end
    case target_kind
    when :ingredient   then @tutorial_gate_policy.allow_right_pickup_ingredient
    when :potionomicon then @tutorial_gate_policy.allow_right_pickup_potionomicon
    else                    @tutorial_gate_policy.allow_right_pickup_other
    end
  end

  def can_tutorial_use?(side : Alchemy::HandSide) : Bool
    return true unless @tutorial_gate_policy.active
    side == Alchemy::HandSide::Left ? @tutorial_gate_policy.allow_use_left : @tutorial_gate_policy.allow_use_right
  end

  def can_tutorial_secondary_use?(side : Alchemy::HandSide) : Bool
    return true unless @tutorial_gate_policy.active
    side == Alchemy::HandSide::Left ? @tutorial_gate_policy.allow_secondary_left : @tutorial_gate_policy.allow_secondary_right
  end

  def can_tutorial_throw?(side : Alchemy::HandSide) : Bool
    return true unless @tutorial_gate_policy.active
    side == Alchemy::HandSide::Left ? @tutorial_gate_policy.allow_left_throw : @tutorial_gate_policy.allow_right_throw
  end

  # Gently drops the held ingredient/flask in `side` and equips `WorldPotionomicon` in a single action
  # when `@tutorial_gate_policy.allow_smart_book_swap` is active during the Potionomicon tutorial gate.
  def try_smart_swap_to_potionomicon!(side : Alchemy::HandSide, world_book : WorldPotionomicon? = nil) : Bool
    return false unless @tutorial_gate_policy.active && @tutorial_gate_policy.allow_smart_book_swap
    return false unless can_tutorial_pickup_kind?(side, :potionomicon)
    slot = slot_for(side)
    return false unless slot.holds_ingredient? && (spec = slot.ingredient)

    spawn_world_ingredient_at_feet!(side, spec)
    slot.clear_item!(preserve_motion: false)
    update_hand_card_visual!(side)
    if equip_potionomicon!(side)
      if (wb = world_book) && !wb.pointer.null? && wb.alive?
        wb.queue_free
      end
      return true
    end
    false
  end

  @left_hand_sprite : Godot::Sprite2D? = nil
  @left_hold_marker : Godot::Marker2D? = nil
  @left_pivot_marker : Godot::Marker2D? = nil
  @left_hand_corner_offset : Vector2 = Vector2.new(267.0_f32, -83.0_f32)
  @left_hand_scale : Vector2 = Vector2.new(0.42_f32, 0.42_f32)
  @left_hand_base_rot : Float32 = 0.0_f32
  @left_marker_local : Vector2 = Vector2.new(-35.714287_f32, -73.809654_f32)
  @left_pivot_local : Vector2 = Vector2.new(-185.7143_f32, 540.47614_f32)
  @left_tex_width : Float32 = 1000.0_f32
  @left_tex_height : Float32 = 1200.0_f32
  @left_arm_height : Float32 = 504.0_f32

  @right_hand_sprite : Godot::Sprite2D? = nil
  @right_hold_marker : Godot::Marker2D? = nil
  @right_pivot_marker : Godot::Marker2D? = nil
  @right_hand_corner_offset : Vector2 = Vector2.new(-250.0_f32, -86.0_f32)
  @right_hand_scale : Vector2 = Vector2.new(-0.42_f32, 0.42_f32)
  @right_hand_base_rot : Float32 = 0.0_f32
  @right_marker_local : Vector2 = Vector2.new(-35.714287_f32, -73.809654_f32)
  @right_pivot_local : Vector2 = Vector2.new(-185.7143_f32, 540.47614_f32)
  @right_tex_width : Float32 = 1000.0_f32
  @right_tex_height : Float32 = 1200.0_f32
  @right_arm_height : Float32 = 504.0_f32

  @left_card_root : Godot::Control? = nil
  @left_card_tex : Godot::TextureRect? = nil
  @left_charge_bg : Godot::ColorRect? = nil
  @left_charge_fill : Godot::ColorRect? = nil

  @right_card_root : Godot::Control? = nil
  @right_card_tex : Godot::TextureRect? = nil
  @right_charge_bg : Godot::ColorRect? = nil
  @right_charge_fill : Godot::ColorRect? = nil

  FLASK_HUD_ICON_SIZE        = 180.0_f32
  POTIONOMICON_HUD_ICON_SIZE = 240.0_f32
  @left_flask_mat : Godot::ShaderMaterial? = nil
  @right_flask_mat : Godot::ShaderMaterial? = nil
  @flask_liquid_cfg : CrShader::Liquid::OrbLiquidConfig = CrShader::Liquid::OrbLiquidConfig.new(
    require_shake_to_mix: true,
    settle_damping_scale: 0.95_f32
  )
  @prev_player_vel : Vector3 = Vector3.zero
  @prev_cam_yaw : Float32 = 0.0_f32
  @has_prev_player : Bool = false
  getter current_light_modulate : Color = Color.new(1.0_f32, 1.0_f32, 1.0_f32, 1.0_f32)
  @has_light_sample : Bool = false

  def held_flask_shader_material_for(side : Alchemy::HandSide) : Godot::ShaderMaterial?
    side == Alchemy::HandSide::Left ? @left_flask_mat : @right_flask_mat
  end

  def hand_sprite_for(side : Alchemy::HandSide) : Godot::Sprite2D?
    side == Alchemy::HandSide::Left ? @left_hand_sprite : @right_hand_sprite
  end

  def hold_marker_for(side : Alchemy::HandSide) : Godot::Marker2D?
    side == Alchemy::HandSide::Left ? @left_hold_marker : @right_hold_marker
  end

  def pivot_marker_for(side : Alchemy::HandSide) : Godot::Marker2D?
    side == Alchemy::HandSide::Left ? @left_pivot_marker : @right_pivot_marker
  end

  def held_ingredient_control_for(side : Alchemy::HandSide) : Godot::Control?
    side == Alchemy::HandSide::Left ? @left_card_root : @right_card_root
  end

  def slot_for(side : Alchemy::HandSide) : Alchemy::HandSlot
    side == Alchemy::HandSide::Left ? @left_slot : @right_slot
  end

  def any_hand_using? : Bool
    @left_slot.is_using || @right_slot.is_using
  end

  def any_hand_turning_page? : Bool
    @left_slot.is_turning_page || @right_slot.is_turning_page
  end

  def active_journal : Alchemy::DiscoveryJournal
    @journal_override || Alchemy::DiscoveryJournal.active
  end

  # Pure math helper: computes normalized `[0.0 .. 1.0]` throw charge ratio from hold duration.
  def compute_charge_ratio(elapsed : Float32) : Float32
    return 0.0_f32 if elapsed <= @tap_drop_threshold
    span = Math.max(@max_throw_charge_time - @tap_drop_threshold, 0.05_f32)
    ((elapsed - @tap_drop_threshold) / span).clamp(0.0_f32, 1.0_f32)
  end

  # Pure math helper: maps normalized charge ratio `[0.0 .. 1.0]` to launch speed `(m/s)`.
  def compute_launch_speed(charge_ratio : Float32) : Float32
    r = charge_ratio.clamp(0.0_f32, 1.0_f32)
    # Quadratic ease-out so mid-charges feel punchy while tap == min_drop_speed
    eased = 1.0_f32 - (1.0_f32 - r) * (1.0_f32 - r)
    @min_drop_speed + (@max_throw_speed - @min_drop_speed) * eased
  end

  def compute_windup_pose(side : Alchemy::HandSide, charge_ratio : Float32, phase : Float32) : Tuple(Vector2, Float32)
    return {Vector2.zero, 0.0_f32} if charge_ratio <= 0.001_f32
    dir = side == Alchemy::HandSide::Left ? -1.0_f32 : 1.0_f32
    tremor_amp = charge_ratio > 0.85_f32 ? (charge_ratio - 0.85_f32) * 20.0_f32 : 0.0_f32
    tremor_x = Math.sin(phase * 46.0_f32).to_f32 * tremor_amp
    tremor_y = Math.cos(phase * 53.0_f32).to_f32 * tremor_amp * 0.7_f32

    pull_x = dir * (28.0_f32 * charge_ratio) + tremor_x
    pull_y = 42.0_f32 * charge_ratio + tremor_y
    rot = dir * (0.24_f32 * charge_ratio)
    {Vector2.new(pull_x, pull_y), rot}
  end

  def _ready : Void
    if !@pointer.null? && alive?
      set("layout_mode", 1_i64)
      set_anchors_and_offsets_preset(Godot::Control::LayoutPreset::PresetFullRect)
      set_mouse_filter(Godot::Control::MouseFilter::MouseFilterIgnore)
      # Run after child `PotionOrb` `_process` (priority 0) so `HandLeft`/`HandRight`
      # and `OrbHolder` lock to the exact same frame's shake offset with zero 1-frame lag.
      set_process_priority(1_i64)
    end
    cache_hand_rig_nodes!
    unless Godot.editor_hint?
      if player = find_succ_player
        Alchemy.configure_player_physics!(player)
      end
      build_hud_overlay!
      PlayerHands.load_orb_packed_scene
      register_discovery_listener!
      update_hand_and_item_transforms!(Alchemy::HandSide::Left, 0.0_f32)
      update_hand_and_item_transforms!(Alchemy::HandSide::Right, 0.0_f32)
      refresh_world_lighting!(0.0_f32)
    end
    set_process(!Godot.editor_hint?)
    set_process_input(!Godot.editor_hint?)
  end

  def _exit_tree : Void
    Alchemy::DiscoveryJournal.active.remove_listener(object_id)
  end

  private def register_discovery_listener! : Void
    return if @pointer.null? || !alive?
    Alchemy::DiscoveryJournal.active.add_listener(object_id) do |spec|
      if !@pointer.null? && alive? && @journal_override.nil?
        on_spec_discovered!(spec)
      end
    end
  end

  private def on_spec_discovered!(spec : Alchemy::IngredientSpec) : Void
    @last_discovered_id = spec.id
    ensure_discovery_popup!.announce!(spec.display_name)
    if (ov = @potionomicon_overlay) && ov.is_open?
      ov.refresh_spread_pages!
    end
    if !@pointer.null? && alive?
      emit(item_discovered, spec.id, spec.display_name)
    end
  end

  def record_item_discovery!(ingredient_id : String, list : IngredientList? = nil) : Bool
    j = active_journal
    if j.same?(Alchemy::DiscoveryJournal.active) && !@pointer.null? && alive?
      !j.discover!(ingredient_id, list, notify: true).nil?
    else
      if spec = j.discover!(ingredient_id, list, notify: false)
        on_spec_discovered!(spec)
        true
      else
        false
      end
    end
  end

  private def ensure_discovery_popup! : DiscoveryPopup
    if existing = @discovery_popup
      return existing
    end
    popup : DiscoveryPopup? = nil
    if !@pointer.null? && alive? && Godot::Bridge.init_done?
      if Godot::ResourceLoader.exists(Alchemy::DISCOVERY_POPUP_SCENE)
        if packed = Godot::ResourceLoader.load(Alchemy::DISCOVERY_POPUP_SCENE).godot_as?(Godot::PackedScene)
          popup = packed.instantiate.godot_as?(DiscoveryPopup)
        end
      end
      popup ||= Godot.create(DiscoveryPopup)
      if (p = popup) && !p.pointer.null?
        add_child(p) if p.get_parent.pointer.null?
      end
    else
      popup = DiscoveryPopup.new
    end
    resolved = popup.not_nil!
    @discovery_popup = resolved
    resolved
  end

  private def ensure_potionomicon_overlay! : PotionomiconOverlay
    if existing = @potionomicon_overlay
      existing.journal_override = @journal_override if @journal_override
      return existing
    end
    ov = if !@pointer.null? && alive? && Godot::Bridge.init_done?
           inst = Godot.create(PotionomiconOverlay)
           add_child(inst) if !inst.pointer.null? && inst.get_parent.pointer.null?
           inst
         else
           PotionomiconOverlay.new
         end
    ov.journal_override = @journal_override if @journal_override
    @potionomicon_overlay = ov
    ov
  end

  # Equips an ingredient directly into `side` (returns `false` if hand is already occupied).
  def equip_ingredient!(
    side : Alchemy::HandSide,
    spec : Alchemy::IngredientSpec,
    suppress_pickup_bark : Bool = false,
  ) : Bool
    slot = slot_for(side)
    return false unless slot.empty?
    slot.kind = Alchemy::HeldItemKind::Ingredient
    slot.ingredient = spec
    slot.drag_offset = Vector2.zero
    slot.drag_vel = Vector2.zero
    slot.has_prev_marker = false
    slot.prev_marker_vel = Vector2.zero
    if prof = (IngredientList.load_master.find(spec.id).try(&.effective_flask_profile) || spec.flask_profile)
      st = Alchemy::PotionFlasks.build_liquid_state(spec.color, spec.flask_fill, spec.viscosity, prof)
      st.agitation = 0.22_f32
      st.eat_ripple = 0.20_f32
      slot.flask_liquid_state = st
      SfxManager.play_2d!(Audio::SfxBank::GlassClink, volume_db: -9.0_f32, pitch_min: 1.00_f32, pitch_max: 1.08_f32, context: self)
    end
    record_item_discovery!(spec.id)
    update_hand_card_visual!(side)
    if !suppress_pickup_bark
      orb_spoke = if slot_for(side.opposite).holds_orb?
                    !Dialog::PotionOrbVoices.trigger_opposite_hand_pickup!(spec.id).nil?
                  else
                    false
                  end
      if !orb_spoke && !spec.potion?
        Dialog::WizardVoices.trigger_ingredient_pickup!(spec.id)
      end
    end
    if !@pointer.null? && alive?
      emit(item_picked_up, side.value, spec.id)
    end
    true
  end

  # Equips the `Potionomicon` spellbook into `side` (returns `false` if hand is occupied).
  def equip_potionomicon!(side : Alchemy::HandSide) : Bool
    slot = slot_for(side)
    return false unless slot.empty?
    slot.kind = Alchemy::HeldItemKind::Potionomicon
    slot.book_open = false
    slot.is_turning_page = false
    slot.drag_offset = Vector2.zero
    slot.drag_vel = Vector2.zero
    ensure_potionomicon_overlay!
    update_hand_card_visual!(side)
    SfxManager.play_2d!(Audio::SfxBank::BookPickup, volume_db: -3.0_f32, pitch_min: 0.96_f32, pitch_max: 1.04_f32, context: self)
    if !@pointer.null? && alive?
      emit(item_picked_up, side.value, "potionomicon")
    end
    true
  end

  # Toggles the held `Potionomicon` open or closed when pressing Primary Use (`Q` / `E`).
  def toggle_potionomicon!(side : Alchemy::HandSide, vp_sz : Vector2 = current_viewport_size) : Bool
    slot = slot_for(side)
    return false unless slot.holds_potionomicon?

    cancel_throw_charge!(side) if slot.is_charging_throw
    slot.book_open = !slot.book_open
    ov = ensure_potionomicon_overlay!

    if slot.book_open
      # If the opposite hand somehow also had a book open, close it cleanly
      opp = slot_for(side.opposite)
      if opp.holds_potionomicon? && opp.book_open
        opp.book_open = false
        opp.is_turning_page = false
        update_hand_card_visual!(side.opposite)
      end
      ov.open_for_hand!(side, vp_sz)
    else
      slot.is_turning_page = false
      ov.close!
    end

    update_hand_card_visual!(side)
    sync_player_mouse_look_suppression!
    if !@pointer.null? && alive?
      emit(potionomicon_toggled, side.value, slot.book_open)
    end
    true
  end

  def begin_page_turn_drag!(side : Alchemy::HandSide) : Bool
    slot = slot_for(side)
    return false unless slot.holds_potionomicon? && slot.book_open
    return false if slot.is_turning_page
    slot.is_turning_page = true
    ensure_potionomicon_overlay!.begin_page_turn_drag!
    sync_player_mouse_look_suppression!
    true
  end

  def feed_page_turn_mouse_delta!(side : Alchemy::HandSide, dx : Float32) : Void
    slot = slot_for(side)
    return unless slot.holds_potionomicon? && slot.book_open && slot.is_turning_page && dx.finite?
    ensure_potionomicon_overlay!.feed_page_turn_drag!(dx)
  end

  def end_page_turn_drag!(side : Alchemy::HandSide) : Bool
    slot = slot_for(side)
    return false unless slot.is_turning_page
    slot.is_turning_page = false
    allow_tap = !slot.auto_opened_on_turn_press
    slot.auto_opened_on_turn_press = false
    @potionomicon_overlay.try(&.end_page_turn_drag!(allow_quick_tap_flip: allow_tap))
    sync_player_mouse_look_suppression!
    true
  end

  def equip_ingredient_id!(side : Alchemy::HandSide, ingredient_id : String) : Bool
    if spec = IngredientList.load_master.find_spec(ingredient_id)
      equip_ingredient!(side, spec)
    else
      false
    end
  end

  # Equips a non-ingredient plant seed directly into `side` (returns `false` if hand is occupied).
  def equip_seed!(
    side : Alchemy::HandSide,
    plant_spec : Alchemy::PlantSpec,
    suppress_pickup_bark : Bool = false,
  ) : Bool
    slot = slot_for(side)
    return false unless slot.empty?
    slot.kind = Alchemy::HeldItemKind::Seed
    slot.seed = plant_spec
    slot.drag_offset = Vector2.zero
    slot.drag_vel = Vector2.zero
    slot.has_prev_marker = false
    slot.prev_marker_vel = Vector2.zero
    record_item_discovery!(plant_spec.seed_id)
    update_hand_card_visual!(side)
    if !suppress_pickup_bark
      src_3d = slot_for(side.opposite).holds_orb? ? nil : WorldPotionOrb.active_world_orbs.first?
      Dialog::PotionOrbVoices.trigger_seed_pickup!(plant_spec.seed_id, source_3d: src_3d)
    end
    if !@pointer.null? && alive?
      emit(item_picked_up, side.value, plant_spec.seed_id)
    end
    true
  end

  def equip_seed_id!(side : Alchemy::HandSide, seed_id : String, suppress_pickup_bark : Bool = false) : Bool
    if pspec = PlantList.load_master.find_spec_by_seed_id(seed_id)
      equip_seed!(side, pspec, suppress_pickup_bark: suppress_pickup_bark)
    else
      false
    end
  end

  # Attempts to plant a held seed from `side` into `target_pot` (or the pot aimed at by the player).
  def try_plant_held_seed_into_pot!(side : Alchemy::HandSide, target_pot : PlantPot? = nil) : Bool
    slot = slot_for(side)
    return false unless slot.holds_seed? && (pspec = slot.seed)
    pot = target_pot || resolve_aimed_plant_pot
    return false unless pot && pot.empty?

    return false unless pot.plant_seed!(pspec)
    slot.clear_item!(preserve_motion: false)
    update_hand_card_visual!(side)
    refresh_hand_z_ordering!
    sync_player_mouse_look_suppression!
    if !@pointer.null? && alive?
      emit(seed_planted_in_pot, side.value, pspec.seed_id, pspec.id)
    end
    true
  end

  @@cached_orb_packed : Godot::PackedScene? = nil
  @@orb_packed_hooked : Bool = false

  def self.load_orb_packed_scene : Godot::PackedScene?
    return nil unless Godot::Bridge.init_done?
    if (cached = @@cached_orb_packed) && !cached.pointer.null?
      return cached
    end
    unless @@orb_packed_hooked
      @@orb_packed_hooked = true
      Godot::Bridge.register_shutdown_callback { @@cached_orb_packed = nil }
    end
    if Godot::ResourceLoader.exists(POTION_ORB_SCENE_PATH)
      if packed = Godot::ResourceLoader.load(POTION_ORB_SCENE_PATH).godot_as?(Godot::PackedScene)
        @@cached_orb_packed = packed
        return packed
      end
    end
    nil
  end

  # Equips a `PotionOrb` into `side` with `snapshot` (returns `false` if hand is already occupied).
  def equip_orb!(
    side : Alchemy::HandSide,
    snapshot : Alchemy::OrbBrewSnapshot = Alchemy::OrbBrewSnapshot.new,
    orb_instance : PotionOrb? = nil,
  ) : PotionOrb?
    slot = slot_for(side)
    return nil unless slot.empty?

    orb : PotionOrb? = orb_instance
    if orb.nil? && !@pointer.null? && alive? && Godot::Bridge.init_done?
      if packed = PlayerHands.load_orb_packed_scene
        inst_node = packed.instantiate
        orb = inst_node.godot_as?(PotionOrb)
      end
      if orb.nil?
        orb = Godot.create(PotionOrb)
      end
    elsif orb.nil?
      orb = PotionOrb.new
    end

    resolved_orb = orb.not_nil!
    resolved_orb.managed_by_hands = true
    if !@pointer.null? && alive? && !resolved_orb.pointer.null?
      resolved_orb.set_process_input(false)
      resolved_orb.set_process_unhandled_input(false)
      add_child(resolved_orb) if resolved_orb.get_parent.pointer.null?
    end
    resolved_orb.dock_in_hand!(side)
    resolved_orb.restore_snapshot!(snapshot)

    slot.kind = Alchemy::HeldItemKind::Orb
    slot.orb = resolved_orb
    slot.drag_offset = Vector2.zero
    slot.drag_vel = Vector2.zero
    resolved_orb.apply_external_light_modulate!(@current_light_modulate) if @has_light_sample
    update_hand_card_visual!(side)
    update_hand_and_item_transforms!(side, 0.0_f32)

    if !@pointer.null? && alive?
      emit(item_picked_up, side.value, "potion_orb")
    end
    resolved_orb
  end

  # Equips a `HeldDemonOrb` into `side` with `snapshot` (returns `nil` if hand is already occupied).
  def equip_demon_orb!(
    side : Alchemy::HandSide,
    snapshot : Alchemy::DemonOrbSnapshot = Alchemy::DemonOrbSnapshot.new,
    orb_instance : HeldDemonOrb? = nil,
  ) : HeldDemonOrb?
    slot = slot_for(side)
    return nil unless slot.empty?

    dorb : HeldDemonOrb? = orb_instance
    if dorb.nil? && !@pointer.null? && alive? && Godot::Bridge.init_done?
      dorb = Godot.create(HeldDemonOrb)
    elsif dorb.nil?
      dorb = HeldDemonOrb.new
    end

    resolved = dorb.not_nil!
    resolved.managed_by_hands = true
    if !@pointer.null? && alive? && !resolved.pointer.null?
      resolved.set_process_input(false)
      resolved.set_process_unhandled_input(false)
      add_child(resolved) if resolved.get_parent.pointer.null?
    end
    resolved.dock_in_hand!(side)
    resolved.restore_snapshot!(snapshot)

    slot.kind = Alchemy::HeldItemKind::DemonOrb
    slot.demon_orb = resolved
    slot.drag_offset = Vector2.zero
    slot.drag_vel = Vector2.zero
    resolved.apply_external_light_modulate!(@current_light_modulate) if @has_light_sample
    update_hand_card_visual!(side)
    update_hand_and_item_transforms!(side, 0.0_f32)

    if !@pointer.null? && alive?
      emit(item_picked_up, side.value, "demon_orb")
    end
    resolved
  end

  # Delivers a claimed Demon Orb offering (`demonseed`, `imps_tail`, or `eye_of_beholding`)
  # into `preferred_side` if empty, or spawns it on the ground in front of the player's feet.
  def deliver_demon_orb_reward!(
    preferred_side : Alchemy::HandSide,
    drop_from_side : Alchemy::HandSide,
    reward : Alchemy::DemonOrbReward,
  ) : Bool
    @last_extracted_to_hand_id = nil
    @last_dumped_at_feet_id = nil
    @last_dumped_world_item = nil
    @last_dumped_world_seed = nil

    if reward.seed?
      pspec = PlantList.load_master.find_spec_by_seed_id(reward.item_id)
      return false unless pspec
      if slot_for(preferred_side).empty?
        equip_seed!(preferred_side, pspec, suppress_pickup_bark: true)
        @last_extracted_to_hand_id = pspec.seed_id
      else
        record_item_discovery!(pspec.seed_id)
        @last_dumped_at_feet_id = pspec.seed_id
        @last_dumped_world_seed = spawn_world_seed_at_feet!(drop_from_side, pspec)
      end
    else
      ispec = IngredientList.load_master.find_spec(reward.item_id)
      return false unless ispec
      if slot_for(preferred_side).empty?
        equip_ingredient!(preferred_side, ispec, suppress_pickup_bark: true)
        @last_extracted_to_hand_id = ispec.id
      else
        record_item_discovery!(ispec.id)
        @last_dumped_at_feet_id = ispec.id
        @last_dumped_world_item = spawn_world_ingredient_at_feet!(drop_from_side, ispec)
      end
    end

    @last_claimed_demon_item_id = reward.item_id
    if !@pointer.null? && alive?
      emit(demon_orb_offering_claimed, preferred_side.value, reward.item_id)
    end
    true
  end

  # Starts primary Use (`Q` Left / `E` Right) on `side`.
  def begin_use!(side : Alchemy::HandSide) : Bool
    return false unless can_tutorial_use?(side)
    slot = slot_for(side)
    return false if slot.empty? || slot.is_using

    if slot.holds_potionomicon?
      return toggle_potionomicon!(side)
    end

    if slot.holds_seed? && try_plant_held_seed_into_pot!(side)
      return true
    end

    # Cancel any in-progress throw windup on this hand
    if slot.is_charging_throw
      cancel_throw_charge!(side)
    end

    slot.is_using = true
    if slot.holds_orb?
      slot.orb.try(&.set_shake_held(true, manage_mouse_capture: false))
    elsif slot.holds_demon_orb?
      slot.demon_orb.try(&.set_jostle_held!(true))
    end
    refresh_hand_z_ordering!
    sync_player_mouse_look_suppression!
    true
  end

  # Feeds mouse motion `(dx, dy)` while `Q` or `E` is held on `side`.
  def feed_use_mouse_delta!(
    side : Alchemy::HandSide,
    dx : Float32,
    dy : Float32,
    viewport_size : Vector2 = current_viewport_size,
  ) : Void
    slot = slot_for(side)
    return unless slot.is_using && dx.finite? && dy.finite?

    if slot.holds_orb?
      slot.orb.try(&.feed_shake_mouse_delta(dx, dy))
    elsif slot.holds_demon_orb?
      slot.demon_orb.try(&.feed_jostle_mouse_delta!(dx, dy))
    elsif slot.holds_ingredient? || slot.holds_seed?
      rest_marker = rest_hold_marker_position(side, viewport_size)
      pad_x = Alchemy::HandSlot::ICON_HALF * 0.5_f32
      min_tx = pad_x - rest_marker.x
      max_tx = Math.max(min_tx, viewport_size.x - pad_x - rest_marker.x)
      min_ty = pad_x - rest_marker.y
      max_ty = Math.max(min_ty, viewport_size.y - 20.0_f32 - rest_marker.y)

      slot.drag_offset = Vector2.new(
        (slot.drag_offset.x + dx).clamp(min_tx, max_tx),
        (slot.drag_offset.y + dy).clamp(min_ty, max_ty)
      )
      slot.drag_vel = Vector2.zero

      update_hand_and_item_transforms!(side, 0.0_f32, viewport_size)

      # Only real ingredients trigger hover anticipation on the opposite hand's PotionOrb (seeds are not ingredients!)
      if slot.holds_ingredient?
        opp = slot_for(side.opposite)
        if opp.holds_orb? && (opp_orb = opp.orb)
          actual_marker = current_hold_marker_position(side, viewport_size)
          hovering = opp_orb.screen_drop_rect(viewport_size).has_point(actual_marker)
          opp_orb.set_ingredient_hover!(hovering)
        end
      end
    end
  end

  # Ends primary Use (`Q` Left / `E` Right) on `side`.
  # Returns `true` if a dragged ingredient was fed into and consumed by the opposite hand's `PotionOrb`.
  def end_use!(
    side : Alchemy::HandSide,
    viewport_size : Vector2 = current_viewport_size,
  ) : Bool
    slot = slot_for(side)
    return false unless slot.is_using

    slot.is_using = false
    consumed = false

    if slot.holds_orb?
      slot.orb.try(&.set_shake_held(false, manage_mouse_capture: false))
    elsif slot.holds_demon_orb?
      slot.demon_orb.try(&.set_jostle_held!(false))
    elsif slot.holds_ingredient? && (ing_spec = slot.ingredient)
      opp = slot_for(side.opposite)
      if opp.holds_orb? && (opp_orb = opp.orb)
        opp_orb.set_ingredient_hover!(false)
        center = current_hold_marker_position(side, viewport_size)
        if opp_orb.screen_drop_rect(viewport_size).has_point(center)
          opp_orb.feed_recipe_ingredient(ing_spec)
          # Preserve `drag_offset` so the empty hand smoothly springs back to rest!
          slot.clear_item!(preserve_motion: true)
          consumed = true
          update_hand_card_visual!(side)
          if !@pointer.null? && alive?
            emit(ingredient_fed_to_orb, side.value, ing_spec.id)
          end
        end
      end
    end

    refresh_hand_z_ordering!
    sync_player_mouse_look_suppression!
    consumed
  end

  # Triggers Secondary Use (`TAB` Left / `R` Right) on `side`.
  # When dumping a `PotionOrb` containing a brewed potion/byproduct result:
  # - If the opposite hand is empty, equips the potion result directly into that empty hand!
  # - If both hands are full, spawns the potion result on the ground at the player's feet!
  def trigger_secondary_use!(side : Alchemy::HandSide) : Bool
    return false unless can_tutorial_secondary_use?(side)
    slot = slot_for(side)
    return false if slot.empty?

    if slot.holds_demon_orb? && (dorb = slot.demon_orb)
      return false unless dorb.ready_to_claim?
      if reward = dorb.claim_offering!
        deliver_demon_orb_reward!(side.opposite, side, reward)
        if !@pointer.null? && alive?
          emit(secondary_used, side.value, "demon_orb")
        end
        return true
      end
      return false
    end

    if slot.holds_potionomicon?
      was_closed = !slot.book_open
      if was_closed
        toggle_potionomicon!(side)
      end
      if slot.book_open
        res = begin_page_turn_drag!(side)
        slot.auto_opened_on_turn_press = was_closed if res
        return res
      end
      return false
    end

    if slot.holds_orb? && (orb = slot.orb)
      if orb.fill_amount <= 0.01_f32 && orb.current_substance_id.nil? && orb.pending_ingredients.empty?
        return false
      end

      @last_extracted_to_hand_id = nil
      @last_dumped_at_feet_id = nil
      @last_dumped_world_item = nil

      extracted_id = orb.extract_or_dump_contents!
      if (res_id = extracted_id) && !res_id.empty?
        ing_list = orb.ingredient_list_override || IngredientList.load_master
        if res_spec = ing_list.find_spec(res_id)
          opp_side = side.opposite
          if slot_for(opp_side).empty?
            equip_ingredient!(opp_side, res_spec, suppress_pickup_bark: true)
            @last_extracted_to_hand_id = res_spec.id
            if !@pointer.null? && alive?
              emit(potion_extracted_to_hand, opp_side.value, res_spec.id)
            end
          else
            @last_dumped_at_feet_id = res_spec.id
            @last_dumped_world_item = spawn_world_ingredient_at_feet!(side, res_spec)
            if !@pointer.null? && alive?
              emit(potion_dumped_at_feet, res_spec.id)
            end
          end
        end
      end

      if !@pointer.null? && alive?
        emit(secondary_used, side.value, "potion_orb")
      end
      return true
    end
    false
  end

  # Begins `LMB`/`RMB` wind-up throw charge when `side` is holding an item.
  def begin_throw_charge!(side : Alchemy::HandSide) : Bool
    return false unless can_tutorial_throw?(side)
    slot = slot_for(side)
    return false if slot.empty? || slot.is_using || slot.is_turning_page || slot.is_charging_throw
    if slot.holds_potionomicon? && slot.book_open
      toggle_potionomicon!(side)
    end
    slot.is_charging_throw = true
    slot.charge_elapsed = 0.0_f32
    slot.windup_phase = 0.0_f32
    slot.throw_bark_triggered = false
    true
  end

  def advance_throw_charge!(side : Alchemy::HandSide, dt : Float32) : Float32
    slot = slot_for(side)
    return 0.0_f32 unless slot.is_charging_throw
    slot.charge_elapsed += Math.max(dt, 0.0_f32)
    slot.windup_phase += Math.max(dt, 0.0_f32)
    ratio = compute_charge_ratio(slot.charge_elapsed)

    pose_off, pose_rot = compute_windup_pose(side, ratio, slot.windup_phase)
    if slot.holds_orb? && (orb = slot.orb)
      orb.external_windup_offset = pose_off
      orb.external_windup_rot = pose_rot
      orb.external_throw_charge_ratio = ratio
      if ratio >= 0.999_f32 && !slot.throw_bark_triggered
        slot.throw_bark_triggered = true
        Dialog::PotionOrbVoices.trigger_throw_windup!
      end
      orb.simulate_step!(0.0_f32) if ratio >= Alchemy::PotionOrbExpressionFSM::THROW_WINDUP_STARTLE_AT
    elsif slot.holds_demon_orb? && (dorb = slot.demon_orb)
      dorb.external_windup_offset = pose_off
      dorb.external_windup_rot = pose_rot
    end
    ratio
  end

  def cancel_throw_charge!(side : Alchemy::HandSide) : Void
    slot = slot_for(side)
    if slot.is_charging_throw
      ratio = compute_charge_ratio(slot.charge_elapsed)
      wind_off, _wind_rot = compute_windup_pose(side, ratio, slot.windup_phase)
      if slot.holds_ingredient? || slot.holds_seed?
        slot.drag_offset = slot.drag_offset + wind_off
      end
    end
    slot.is_charging_throw = false
    slot.charge_elapsed = 0.0_f32
    slot.windup_phase = 0.0_f32
    slot.throw_bark_triggered = false
    if slot.holds_orb? && (orb = slot.orb)
      orb.external_windup_offset = Vector2.zero
      orb.external_windup_rot = 0.0_f32
      orb.external_throw_charge_ratio = 0.0_f32
    elsif slot.holds_demon_orb? && (dorb = slot.demon_orb)
      dorb.external_windup_offset = Vector2.zero
      dorb.external_windup_rot = 0.0_f32
    end
  end

  # Releases `LMB`/`RMB` throw charge, spawning the physical 3D world item (when in SceneTree)
  # and returning `{item_id, launch_speed, charge_ratio}`.
  def release_throw_charge!(side : Alchemy::HandSide) : NamedTuple(thrown: Bool, item_id: String, speed: Float32, ratio: Float32)
    slot = slot_for(side)
    unless slot.is_charging_throw && !slot.empty?
      return {thrown: false, item_id: "", speed: 0.0_f32, ratio: 0.0_f32}
    end

    ratio = compute_charge_ratio(slot.charge_elapsed)
    wind_off, _wind_rot = compute_windup_pose(side, ratio, slot.windup_phase)
    launch_speed = compute_launch_speed(ratio)
    item_id = ""

    if slot.holds_orb? && (orb = slot.orb)
      item_id = "potion_orb"
      orb.set_shake_held(false, manage_mouse_capture: false)
      orb.external_windup_offset = Vector2.zero
      orb.external_windup_rot = 0.0_f32
      snap = orb.export_snapshot(extra_agitation: 0.18_f32 + ratio * 0.85_f32)
      orb.external_throw_charge_ratio = 0.0_f32

      spawn_dropped_world_orb!(side, snap, launch_speed, ratio)
      if !orb.pointer.null? && orb.alive?
        orb.queue_free
      end
    elsif slot.holds_demon_orb? && (dorb = slot.demon_orb)
      item_id = "demon_orb"
      dorb.set_jostle_held!(false)
      dorb.external_windup_offset = Vector2.zero
      dorb.external_windup_rot = 0.0_f32
      snap = dorb.export_snapshot

      spawn_dropped_world_demon_orb!(side, snap, launch_speed, ratio)
      if !dorb.pointer.null? && dorb.alive?
        dorb.queue_free
      end
    elsif slot.holds_ingredient? && (spec = slot.ingredient)
      item_id = spec.id
      spawn_dropped_world_ingredient!(side, spec, launch_speed, ratio)
    elsif slot.holds_seed? && (seed_spec = slot.seed)
      item_id = seed_spec.seed_id
      spawn_dropped_world_seed!(side, seed_spec, launch_speed, ratio)
    elsif slot.holds_potionomicon?
      item_id = "potionomicon"
      if slot.book_open
        @potionomicon_overlay.try(&.close!)
      end
      spawn_dropped_world_potionomicon!(side, launch_speed, ratio)
    end

    # Seed residual windup offset so the empty hand springs smoothly back to rest
    slot.clear_item!(preserve_motion: true)
    slot.drag_offset = slot.drag_offset + wind_off
    update_hand_card_visual!(side)
    refresh_hand_z_ordering!
    sync_player_mouse_look_suppression!

    if !@pointer.null? && alive? && !item_id.empty?
      emit(item_thrown, side.value, item_id, launch_speed.to_f64)
    end

    {thrown: !item_id.empty?, item_id: item_id, speed: launch_speed, ratio: ratio}
  end

  def _input(event : Godot::InputEvent) : Void
    return if Godot.editor_hint?

    if player_paused?
      cancel_all_active_actions!
      return
    end

    # 1. Hand Pickup / Charge Throw: `hand_left` (default LMB / LT) & `hand_right` (default RMB / RT)
    if check_action_or_mouse_edge(event, "hand_left", 1_i64, pressed: true)
      handle_hand_pickup_or_throw_press!(Alchemy::HandSide::Left)
      return
    elsif check_action_or_mouse_edge(event, "hand_left", 1_i64, pressed: false)
      if @left_slot.is_charging_throw
        release_throw_charge!(Alchemy::HandSide::Left)
        get_viewport.try(&.set_input_as_handled)
      end
      return
    end

    if check_action_or_mouse_edge(event, "hand_right", 2_i64, pressed: true)
      handle_hand_pickup_or_throw_press!(Alchemy::HandSide::Right)
      return
    elsif check_action_or_mouse_edge(event, "hand_right", 2_i64, pressed: false)
      if @right_slot.is_charging_throw
        release_throw_charge!(Alchemy::HandSide::Right)
        get_viewport.try(&.set_input_as_handled)
      end
      return
    end

    # 2. Primary Use: Q (`use_left`) & E (`use_right`)
    if check_action_or_key_edge(event, "use_left", 81_i64, pressed: true)
      if begin_use!(Alchemy::HandSide::Left)
        get_viewport.try(&.set_input_as_handled)
      end
      return
    elsif check_action_or_key_edge(event, "use_left", 81_i64, pressed: false)
      if @left_slot.is_using
        end_use!(Alchemy::HandSide::Left)
        get_viewport.try(&.set_input_as_handled)
      end
      return
    end

    if check_action_or_key_edge(event, "use_right", 69_i64, pressed: true)
      if begin_use!(Alchemy::HandSide::Right)
        get_viewport.try(&.set_input_as_handled)
      end
      return
    elsif check_action_or_key_edge(event, "use_right", 69_i64, pressed: false)
      if @right_slot.is_using
        end_use!(Alchemy::HandSide::Right)
        get_viewport.try(&.set_input_as_handled)
      end
      return
    end

    # 3. Secondary Use: TAB (`use_secondary_left`, 4194306) & R (`use_secondary_right`, 82)
    if check_action_or_key_edge(event, "use_secondary_left", 4194306_i64, pressed: true)
      if trigger_secondary_use!(Alchemy::HandSide::Left)
        get_viewport.try(&.set_input_as_handled)
      end
      return
    elsif check_action_or_key_edge(event, "use_secondary_left", 4194306_i64, pressed: false)
      if @left_slot.is_turning_page
        end_page_turn_drag!(Alchemy::HandSide::Left)
        get_viewport.try(&.set_input_as_handled)
      end
      return
    end

    if check_action_or_key_edge(event, "use_secondary_right", 82_i64, pressed: true)
      if trigger_secondary_use!(Alchemy::HandSide::Right)
        get_viewport.try(&.set_input_as_handled)
      end
      return
    elsif check_action_or_key_edge(event, "use_secondary_right", 82_i64, pressed: false)
      if @right_slot.is_turning_page
        end_page_turn_drag!(Alchemy::HandSide::Right)
        get_viewport.try(&.set_input_as_handled)
      end
      return
    end

    # 4. Mouse Motion while Q/E is held or TAB/R is dragging a Potionomicon page turn
    if (mm = event.as_a?(Godot::InputEventMouseMotion)) && (any_hand_using? || any_hand_turning_page?)
      rel = mm.get_relative
      dx = rel.x.to_f32
      dy = rel.y.to_f32
      vp_sz = current_viewport_size
      feed_use_mouse_delta!(Alchemy::HandSide::Left, dx, dy, vp_sz) if @left_slot.is_using
      feed_use_mouse_delta!(Alchemy::HandSide::Right, dx, dy, vp_sz) if @right_slot.is_using
      feed_page_turn_mouse_delta!(Alchemy::HandSide::Left, dx) if @left_slot.is_turning_page
      feed_page_turn_mouse_delta!(Alchemy::HandSide::Right, dx) if @right_slot.is_turning_page
      get_viewport.try(&.set_input_as_handled)
    end
  end

  def _process(delta : Float64) : Void
    return if Godot.editor_hint?
    dt = delta.to_f32
    return if dt <= 0.0_f32

    if player_paused?
      cancel_all_active_actions!
      refresh_world_lighting!(dt)
      return
    end

    refresh_world_lighting!(dt)
    sample_player_motion_for_held_flasks!(dt)
    step_hand_slot!(Alchemy::HandSide::Left, dt)
    step_hand_slot!(Alchemy::HandSide::Right, dt)
  end

  # Samples active 3D `Environment` ambient light and visible `Light3D` sources at the
  # player's hand position and modulates `HandLeft`, `HandRight`, held ingredients,
  # held potion flasks, and held `PotionOrb` slime to match 3D world lighting.
  def refresh_world_lighting!(dt : Float32 = 0.0_f32) : Color
    return @current_light_modulate if @pointer.null? || !alive? || !is_inside_tree || Godot.editor_hint?

    target = Alchemy::WorldLightSampler.sample_for_context(self, find_succ_player, force_rescan: dt <= 0.0001_f32)
    if !@has_light_sample || dt <= 0.0001_f32
      @current_light_modulate = target
      @has_light_sample = true
    else
      k = (1.0_f32 - Math.exp(-18.0_f32 * Math.min(dt, 0.10_f32))).to_f32.clamp(0.0_f32, 1.0_f32)
      @current_light_modulate = Color.new(
        @current_light_modulate.r.to_f32 + (target.r.to_f32 - @current_light_modulate.r.to_f32) * k,
        @current_light_modulate.g.to_f32 + (target.g.to_f32 - @current_light_modulate.g.to_f32) * k,
        @current_light_modulate.b.to_f32 + (target.b.to_f32 - @current_light_modulate.b.to_f32) * k,
        1.0_f32
      )
    end
    apply_current_light_modulate!
    @current_light_modulate
  end

  private def apply_current_light_modulate! : Void
    return if @pointer.null? || !alive?
    col = @current_light_modulate
    @left_hand_sprite.try { |s| s.set_modulate(col) if !s.pointer.null? && s.alive? }
    @right_hand_sprite.try { |s| s.set_modulate(col) if !s.pointer.null? && s.alive? }
    @left_card_root.try { |c| c.set_modulate(col) if !c.pointer.null? && c.alive? }
    @right_card_root.try { |c| c.set_modulate(col) if !c.pointer.null? && c.alive? }
    @left_slot.orb.try(&.apply_external_light_modulate!(col))
    @right_slot.orb.try(&.apply_external_light_modulate!(col))
    @left_slot.demon_orb.try(&.apply_external_light_modulate!(col))
    @right_slot.demon_orb.try(&.apply_external_light_modulate!(col))
  end

  private def sample_player_motion_for_held_flasks!(dt : Float32) : Void
    return unless dt > 0.0001_f32
    p = find_succ_player
    return unless p && p.alive?

    vel = p.get_velocity
    yaw = p.get_rotation.y.to_f32
    if @has_prev_player && !player_paused?
      delta_vel = vel - @prev_player_vel
      raw_dyaw = yaw - @prev_cam_yaw
      basis = p.get_global_transform.basis
      local_dv_x = basis.x.dot(delta_vel).to_f32
      local_dv_y = delta_vel.y.to_f32
      ix, iy, iang = PotionOrb.compute_passive_sway_impulses(local_dv_x, local_dv_y, raw_dyaw)
      {@left_slot, @right_slot}.each do |slot|
        if slot.holds_ingredient? && (spec = slot.ingredient) && spec.flask?
          slot.flask_liquid_state.apply_motion_impulse!(ix, iy, iang, @flask_liquid_cfg)
        end
      end
    else
      @has_prev_player = true
    end
    @prev_player_vel = vel
    @prev_cam_yaw = yaw
  rescue
  end

  private def step_hand_slot!(side : Alchemy::HandSide, dt : Float32) : Void
    slot = slot_for(side)
    clamped_dt = Math.min(dt, 0.05_f32)

    ratio = 0.0_f32
    if slot.is_charging_throw
      ratio = advance_throw_charge!(side, dt)
    end

    # Smooth critically-damped return spring for unconsumed dragged ingredients AND
    # empty hands returning across the screen after feeding an orb or releasing a throw!
    if !slot.is_using && !slot.holds_orb? && !slot.holds_demon_orb?
      if slot.drag_offset.length_squared > 0.04_f32 || slot.drag_vel.length_squared > 0.25_f32
        omega = @drag_return_spring_speed.clamp(4.0_f32, 30.0_f32)
        zeta = 0.92_f32
        ax = -(omega * omega) * slot.drag_offset.x - (2.0_f32 * zeta * omega) * slot.drag_vel.x
        ay = -(omega * omega) * slot.drag_offset.y - (2.0_f32 * zeta * omega) * slot.drag_vel.y
        slot.drag_vel = Vector2.new(slot.drag_vel.x + ax * clamped_dt, slot.drag_vel.y + ay * clamped_dt)
        slot.drag_offset = Vector2.new(slot.drag_offset.x + slot.drag_vel.x * clamped_dt, slot.drag_offset.y + slot.drag_vel.y * clamped_dt)
      else
        slot.drag_offset = Vector2.zero
        slot.drag_vel = Vector2.zero
      end
    end

    update_hand_and_item_transforms!(side, ratio)
    step_held_flask_liquid!(side, clamped_dt)
  end

  private def step_held_flask_liquid!(side : Alchemy::HandSide, dt : Float32) : Void
    return if dt <= 0.0001_f32
    slot = slot_for(side)
    return unless slot.holds_ingredient? && (spec = slot.ingredient)
    prof = IngredientList.load_master.find(spec.id).try(&.effective_flask_profile) || spec.flask_profile
    return unless prof

    marker_now = current_hold_marker_position(side)
    if slot.has_prev_marker
      vel_now = (marker_now - slot.prev_marker_pos) / dt
      dv_x = (vel_now.x - slot.prev_marker_vel.x).clamp(-1400.0_f32, 1400.0_f32)
      dv_y = (vel_now.y - slot.prev_marker_vel.y).clamp(-1200.0_f32, 1200.0_f32)
      if dv_x.abs > 0.25_f32 || dv_y.abs > 0.25_f32
        slot.flask_liquid_state.apply_motion_impulse!(dv_x * 0.85_f32, dv_y * 0.65_f32, 0.0_f32, @flask_liquid_cfg)
      end
      slot.prev_marker_vel = vel_now
    else
      slot.has_prev_marker = true
      slot.prev_marker_vel = Vector2.zero
    end
    slot.prev_marker_pos = marker_now

    snap = slot.flask_liquid_state.step!(dt, @flask_liquid_cfg)
    mat = side == Alchemy::HandSide::Left ? @left_flask_mat : @right_flask_mat
    if mat && !mat.pointer.null? && mat.alive?
      Alchemy::PotionFlasks.sync_shader_material!(mat, prof, snap, container_tilt: 0.0_f32, auto_slosh: 0.12_f32)
    end
  end

  def try_pickup_or_world_interact!(side : Alchemy::HandSide) : Bool
    return false unless slot_for(side).empty?

    if ov_demon = @aimed_world_demon_orb_override
      return false unless can_tutorial_pickup_kind?(side, :other)
      if ov_demon.ready_to_claim?
        if reward = ov_demon.claim_offering!
          return deliver_demon_orb_reward!(side, side, reward)
        end
        return false
      end
      snap = ov_demon.export_snapshot
      if equip_demon_orb!(side, snap)
        DialogHandler.instance.try(&.transfer_demon_orb_to_held!)
        if !ov_demon.pointer.null? && ov_demon.alive?
          ov_demon.queue_free
        end
        return true
      end
      return false
    end

    player = find_succ_player
    if player && player.alive?
      raw_col = player.get_interact_collider
      if target = resolve_world_item(raw_col)
        if world_orb = target.godot_as?(WorldPotionOrb)
          return false unless can_tutorial_pickup_kind?(side, :other)
          snap = world_orb.brew_snapshot
          if equip_orb!(side, snap)
            SfxManager.play_2d!(Audio::SfxBank::GlassClink, volume_db: -9.5_f32, pitch_min: 0.94_f32, pitch_max: 1.02_f32, context: self)
            DialogHandler.instance.try(&.transfer_potion_orb_to_held!)
            world_orb.queue_free
            return true
          end
        elsif world_demon = target.godot_as?(WorldDemonOrb)
          return false unless can_tutorial_pickup_kind?(side, :other)
          if world_demon.ready_to_claim?
            if reward = world_demon.claim_offering!
              return deliver_demon_orb_reward!(side, side, reward)
            end
            return false
          end
          snap = world_demon.export_snapshot
          if equip_demon_orb!(side, snap)
            SfxManager.play_2d!(Audio::SfxBank::GlassClink, volume_db: -9.0_f32, pitch_min: 0.84_f32, pitch_max: 0.94_f32, context: self)
            DialogHandler.instance.try(&.transfer_demon_orb_to_held!)
            world_demon.queue_free
            return true
          end
        elsif world_ing = target.godot_as?(WorldIngredient)
          return false unless can_tutorial_pickup_kind?(side, :ingredient)
          if !world_ing.detonated?
            spec = world_ing.resolved_spec
            if equip_ingredient!(side, spec)
              world_ing.queue_free
              return true
            end
          end
        elsif world_book = target.godot_as?(WorldPotionomicon)
          return false unless can_tutorial_pickup_kind?(side, :potionomicon)
          if equip_potionomicon!(side)
            world_book.queue_free
            return true
          end
        elsif world_seed = target.godot_as?(WorldSeed)
          return false unless can_tutorial_pickup_kind?(side, :other)
          pspec = world_seed.resolved_plant_spec
          if equip_seed!(side, pspec)
            world_seed.queue_free
            return true
          end
        elsif yield_slot = target.godot_as?(PlantYieldSlot)
          return false unless can_tutorial_pickup_kind?(side, :ingredient)
          if (pot = yield_slot.owner_pot) && !yield_slot.picked?
            if harvested = pot.harvest_slot!(yield_slot.slot_index)
              if equip_ingredient!(side, harvested)
                return true
              end
            end
          end
        elsif pot = target.godot_as?(PlantPot)
          return false unless can_tutorial_pickup_kind?(side, :ingredient)
          if pot.mature? && pot.remaining_yield_count > 0
            if harvested = pot.harvest_next_available!
              if equip_ingredient!(side, harvested)
                return true
              end
            end
          end
        end
      end

      return false unless can_tutorial_pickup_kind?(side, :other)
      # Empty-hand click on a non-pickup world `Interactable` (e.g. `InteractButton`)
      return true if player.trigger_interact
    else
      return false unless can_tutorial_pickup_kind?(side, :other)
    end

    # If the opposite hand is holding a begging `HeldDemonOrb`, clicking with this empty hand reaches into it!
    opp = slot_for(side.opposite)
    if opp.holds_demon_orb? && (held_demon = opp.demon_orb) && held_demon.ready_to_claim?
      if reward = held_demon.claim_offering!
        return deliver_demon_orb_reward!(side, side.opposite, reward)
      end
    end

    false
  end

  private def resolve_world_item(node : Godot::Node?) : Godot::Node?
    curr = node
    while curr && !curr.pointer.null? && curr.alive?
      if curr.godot_as?(WorldPotionOrb) ||
         curr.godot_as?(WorldDemonOrb) ||
         curr.godot_as?(WorldIngredient) ||
         curr.godot_as?(WorldPotionomicon) ||
         curr.godot_as?(WorldSeed) ||
         curr.godot_as?(PlantYieldSlot) ||
         curr.godot_as?(PlantPot)
        return curr
      end
      curr = curr.get_parent
    end
    nil
  end

  private def resolve_aimed_plant_pot : PlantPot?
    player = find_succ_player
    return nil unless player && player.alive?
    curr : Godot::Node? = player.get_interact_collider
    while curr && !curr.pointer.null? && curr.alive?
      if pot = curr.godot_as?(PlantPot)
        return pot
      elsif yslot = curr.godot_as?(PlantYieldSlot)
        return yslot.owner_pot
      end
      curr = curr.get_parent
    end
    nil
  end

  private def compute_drop_spawn_transform(side : Alchemy::HandSide) : Tuple(Godot::Node?, Vector3, Vector3, Vector3)
    player = find_succ_player
    return {nil, Vector3.zero, Vector3::FORWARD, Vector3.zero} unless player && player.alive?

    scene_root : Godot::Node? = nil
    if !@pointer.null? && is_inside_tree
      t = get_tree
      if !t.pointer.null? && t.alive?
        cs = t.get_current_scene
        scene_root = cs if !cs.pointer.null? && cs.alive?
      end
    end
    if scene_root.nil?
      pp = player.get_parent
      scene_root = pp if !pp.pointer.null? && pp.alive?
    end
    cam_xf = if (rig = player.camera_rig) && (cam = rig.camera) && !cam.pointer.null? && cam.alive?
               cam.global_transform
             elsif (rig = player.camera_rig) && !rig.pointer.null? && rig.alive?
               rig.global_transform
             else
               Transform3D.new(player.global_transform.basis, player.global_position + Vector3.new(0.0_f32, 1.55_f32, 0.0_f32))
             end

    fwd = (cam_xf.basis * Vector3::FORWARD).normalized
    right = (cam_xf.basis * Vector3::RIGHT).normalized
    side_sign = side == Alchemy::HandSide::Left ? -1.0_f32 : 1.0_f32

    spawn_dist = 0.90_f32
    if hit_pt = player.get_interact_hit_point
      wall_dist = (hit_pt - cam_xf.origin).length
      spawn_dist = Math.min(spawn_dist, Math.max(wall_dist - 0.28_f32, 0.25_f32))
    end

    origin = cam_xf.origin + fwd * spawn_dist + right * (side_sign * 0.18_f32) + Vector3.new(0.0_f32, -0.10_f32, 0.0_f32)
    {scene_root, origin, fwd, player.velocity}
  end

  private def spawn_dropped_world_orb!(
    side : Alchemy::HandSide,
    snap : Alchemy::OrbBrewSnapshot,
    launch_speed : Float32,
    charge_ratio : Float32,
  ) : Void
    return if @pointer.null? || !alive? || !Godot::Bridge.init_done?
    parent_node, spawn_pos, fwd, player_vel = compute_drop_spawn_transform(side)
    return unless parent_node && !parent_node.pointer.null? && parent_node.alive?

    w_orb = Godot.create(WorldPotionOrb)
    w_orb.set_name("DroppedPotionOrb")
    parent_node.add_child(w_orb)
    w_orb.global_position = spawn_pos
    w_orb.apply_snapshot!(snap)

    vel = player_vel + fwd * launch_speed + Vector3.new(0.0_f32, @throw_upward_lob * charge_ratio, 0.0_f32)
    spin_dir = side == Alchemy::HandSide::Left ? 1.0_f32 : -1.0_f32
    ang_vel = Vector3.new(-2.2_f32 * charge_ratio, spin_dir * 1.8_f32, spin_dir * 3.5_f32 * charge_ratio)
    w_orb.seed_launch_velocity!(vel, ang_vel)
    DialogHandler.instance.try(&.transfer_potion_orb_to_world!(w_orb))
  end

  private def spawn_dropped_world_demon_orb!(
    side : Alchemy::HandSide,
    snap : Alchemy::DemonOrbSnapshot,
    launch_speed : Float32,
    charge_ratio : Float32,
  ) : Void
    return if @pointer.null? || !alive? || !Godot::Bridge.init_done?
    parent_node, spawn_pos, fwd, player_vel = compute_drop_spawn_transform(side)
    return unless parent_node && !parent_node.pointer.null? && parent_node.alive?

    effective_snap = snap
    unless effective_snap.has_home_center
      effective_snap.home_center = Alchemy.clamp_point_to_spire_reach(
        spawn_pos,
        effective_snap.spire_center,
        effective_snap.spire_max_radius,
        effective_snap.min_hover_height,
        effective_snap.max_hover_height,
        0.0_f32
      )
      effective_snap.has_home_center = true
    end

    w_demon = Godot.create(WorldDemonOrb)
    w_demon.set_name("DroppedDemonOrb")
    parent_node.add_child(w_demon)
    w_demon.global_position = spawn_pos
    w_demon.apply_snapshot!(effective_snap)
    w_demon.rebuild_visuals!
    @last_thrown_world_demon_orb = w_demon

    vel = player_vel + fwd * launch_speed
    spin_dir = side == Alchemy::HandSide::Left ? 1.0_f32 : -1.0_f32
    ang_vel = Vector3.new(-1.8_f32 * charge_ratio, spin_dir * 1.5_f32, spin_dir * 2.8_f32 * charge_ratio)
    w_demon.seed_launch_velocity!(vel, ang_vel)
    DialogHandler.instance.try(&.transfer_demon_orb_to_world!(w_demon))
  end

  private def spawn_dropped_world_ingredient!(
    side : Alchemy::HandSide,
    spec : Alchemy::IngredientSpec,
    launch_speed : Float32,
    charge_ratio : Float32,
  ) : Void
    return if @pointer.null? || !alive? || !Godot::Bridge.init_done?
    parent_node, spawn_pos, fwd, player_vel = compute_drop_spawn_transform(side)
    return unless parent_node && !parent_node.pointer.null? && parent_node.alive?

    w_ing = Godot.create(WorldIngredient)
    w_ing.set_name("Dropped_#{spec.id}")
    w_ing.ingredient_id = spec.id
    parent_node.add_child(w_ing)
    w_ing.global_position = spawn_pos
    w_ing.rebuild_visuals!
    is_bomb = (spec.id == "bombshine" || spec.id == "boomshine")
    w_ing.arm_for_impact! if is_bomb
    @last_thrown_world_item = w_ing

    vel = player_vel + fwd * launch_speed + Vector3.new(0.0_f32, @throw_upward_lob * charge_ratio, 0.0_f32)
    spin_dir = side == Alchemy::HandSide::Left ? 1.0_f32 : -1.0_f32
    ang_vel = Vector3.new(-3.0_f32 * charge_ratio, spin_dir * 2.5_f32, spin_dir * 4.0_f32 * charge_ratio)
    low_drag = is_bomb || (w_ing.flask_potion? && launch_speed >= w_ing.min_shatter_impact_speed)
    w_ing.seed_launch_velocity!(vel, ang_vel, low_air_drag: low_drag)
  end

  private def spawn_dropped_world_potionomicon!(
    side : Alchemy::HandSide,
    launch_speed : Float32,
    charge_ratio : Float32,
  ) : Void
    return if @pointer.null? || !alive? || !Godot::Bridge.init_done?
    parent_node, spawn_pos, fwd, player_vel = compute_drop_spawn_transform(side)
    return unless parent_node && !parent_node.pointer.null? && parent_node.alive?

    w_book = Godot.create(WorldPotionomicon)
    w_book.set_name("DroppedPotionomicon")
    parent_node.add_child(w_book)
    w_book.global_position = spawn_pos
    w_book.rebuild_visuals!

    vel = player_vel + fwd * launch_speed + Vector3.new(0.0_f32, @throw_upward_lob * charge_ratio, 0.0_f32)
    spin_dir = side == Alchemy::HandSide::Left ? 1.0_f32 : -1.0_f32
    ang_vel = Vector3.new(-2.4_f32 * charge_ratio, spin_dir * 2.0_f32, spin_dir * 3.2_f32 * charge_ratio)
    w_book.seed_launch_velocity!(vel, ang_vel)
  end

  private def spawn_dropped_world_seed!(
    side : Alchemy::HandSide,
    pspec : Alchemy::PlantSpec,
    launch_speed : Float32,
    charge_ratio : Float32,
  ) : Void
    return if @pointer.null? || !alive? || !Godot::Bridge.init_done?
    parent_node, spawn_pos, fwd, player_vel = compute_drop_spawn_transform(side)
    return unless parent_node && !parent_node.pointer.null? && parent_node.alive?

    w_seed = Godot.create(WorldSeed)
    w_seed.set_name("Dropped_#{pspec.seed_id}")
    w_seed.seed_id = pspec.seed_id
    parent_node.add_child(w_seed)
    w_seed.global_position = spawn_pos
    w_seed.rebuild_visuals!
    @last_thrown_world_seed = w_seed

    vel = player_vel + fwd * launch_speed + Vector3.new(0.0_f32, @throw_upward_lob * charge_ratio, 0.0_f32)
    w_seed.set_linear_velocity(vel)
    spin_dir = side == Alchemy::HandSide::Left ? 1.0_f32 : -1.0_f32
    w_seed.set_angular_velocity(Vector3.new(-2.6_f32 * charge_ratio, spin_dir * 2.1_f32, spin_dir * 3.4_f32 * charge_ratio))
  end

  # Spawns a physical 3D `WorldIngredient` on the ground directly at the player's feet
  # when dumping a brewed potion while both hands are occupied.
  private def spawn_world_ingredient_at_feet!(
    from_side : Alchemy::HandSide,
    spec : Alchemy::IngredientSpec,
  ) : WorldIngredient?
    return nil if @pointer.null? || !alive? || !Godot::Bridge.init_done?

    parent_node : Godot::Node? = nil
    feet_pos = Vector3.zero
    horiz_fwd = Vector3::FORWARD
    horiz_right = Vector3::RIGHT
    base_vel = Vector3.zero

    if (player = find_succ_player) && player.alive?
      if is_inside_tree
        t = get_tree
        if !t.pointer.null? && t.alive?
          cs = t.get_current_scene
          parent_node = cs if !cs.pointer.null? && cs.alive?
        end
      end
      if parent_node.nil?
        pp = player.get_parent
        parent_node = pp if !pp.pointer.null? && pp.alive?
      end

      feet_pos = player.global_position
      raw_fwd = if (rig = player.camera_rig) && (cam = rig.camera) && !cam.pointer.null? && cam.alive?
                  cam.global_transform.basis * Vector3::FORWARD
                else
                  player.global_transform.basis * Vector3::FORWARD
                end
      flat_fwd = Vector3.new(raw_fwd.x, 0.0_f32, raw_fwd.z)
      if flat_fwd.length_squared > 0.0001_f32
        horiz_fwd = flat_fwd.normalized
        horiz_right = Vector3.new(-horiz_fwd.z, 0.0_f32, horiz_fwd.x).normalized
      end

      fwd_dist = 0.34_f32
      if hit_pt = player.get_interact_hit_point
        flat_hit = Vector3.new(hit_pt.x - feet_pos.x, 0.0_f32, hit_pt.z - feet_pos.z)
        fwd_dist = Math.min(fwd_dist, Math.max(flat_hit.length - 0.22_f32, 0.12_f32))
      end

      side_sign = from_side == Alchemy::HandSide::Left ? -1.0_f32 : 1.0_f32
      feet_pos = feet_pos + horiz_fwd * fwd_dist + horiz_right * (side_sign * 0.08_f32) + Vector3.new(0.0_f32, 0.08_f32, 0.0_f32)
      base_vel = Vector3.new(player.velocity.x * 0.25_f32, 0.0_f32, player.velocity.z * 0.25_f32) + horiz_fwd * 0.55_f32
    else
      # Fallback when `PlayerHands` is parented under a generic `Node3D` (e.g. test scenes)
      p = get_parent
      if !p.pointer.null? && p.alive?
        if p3d = p.godot_as?(Godot::Node3D)
          feet_pos = p3d.global_position + Vector3.new(0.0_f32, 0.08_f32, -0.34_f32)
          gp = p3d.get_parent
          parent_node = (!gp.pointer.null? && gp.alive?) ? gp : p3d
        else
          parent_node = p
        end
      end
    end

    return nil unless parent_node && !parent_node.pointer.null? && parent_node.alive?

    w_ing = Godot.create(WorldIngredient)
    w_ing.set_name("Dumped_#{spec.id}")
    w_ing.ingredient_id = spec.id
    parent_node.add_child(w_ing)
    w_ing.global_position = feet_pos
    w_ing.rebuild_visuals!
    w_ing.seed_launch_velocity!(base_vel)
    w_ing
  end

  private def spawn_world_seed_at_feet!(
    from_side : Alchemy::HandSide,
    pspec : Alchemy::PlantSpec,
  ) : WorldSeed?
    return nil if @pointer.null? || !alive? || !Godot::Bridge.init_done?

    parent_node : Godot::Node? = nil
    feet_pos = Vector3.zero
    horiz_fwd = Vector3::FORWARD
    horiz_right = Vector3::RIGHT
    base_vel = Vector3.zero

    if (player = find_succ_player) && player.alive?
      if is_inside_tree
        t = get_tree
        if !t.pointer.null? && t.alive?
          cs = t.get_current_scene
          parent_node = cs if !cs.pointer.null? && cs.alive?
        end
      end
      if parent_node.nil?
        pp = player.get_parent
        parent_node = pp if !pp.pointer.null? && pp.alive?
      end

      feet_pos = player.global_position
      raw_fwd = if (rig = player.camera_rig) && (cam = rig.camera) && !cam.pointer.null? && cam.alive?
                  cam.global_transform.basis * Vector3::FORWARD
                else
                  player.global_transform.basis * Vector3::FORWARD
                end
      flat_fwd = Vector3.new(raw_fwd.x, 0.0_f32, raw_fwd.z)
      if flat_fwd.length_squared > 0.0001_f32
        horiz_fwd = flat_fwd.normalized
        horiz_right = Vector3.new(-horiz_fwd.z, 0.0_f32, horiz_fwd.x).normalized
      end

      fwd_dist = 0.34_f32
      if hit_pt = player.get_interact_hit_point
        flat_hit = Vector3.new(hit_pt.x - feet_pos.x, 0.0_f32, hit_pt.z - feet_pos.z)
        fwd_dist = Math.min(fwd_dist, Math.max(flat_hit.length - 0.22_f32, 0.12_f32))
      end

      side_sign = from_side == Alchemy::HandSide::Left ? -1.0_f32 : 1.0_f32
      feet_pos = feet_pos + horiz_fwd * fwd_dist + horiz_right * (side_sign * 0.08_f32) + Vector3.new(0.0_f32, 0.08_f32, 0.0_f32)
      base_vel = Vector3.new(player.velocity.x * 0.25_f32, 0.0_f32, player.velocity.z * 0.25_f32) + horiz_fwd * 0.55_f32
    else
      p = get_parent
      if !p.pointer.null? && p.alive?
        if p3d = p.godot_as?(Godot::Node3D)
          feet_pos = p3d.global_position + Vector3.new(0.0_f32, 0.08_f32, -0.34_f32)
          gp = p3d.get_parent
          parent_node = (!gp.pointer.null? && gp.alive?) ? gp : p3d
        else
          parent_node = p
        end
      end
    end

    return nil unless parent_node && !parent_node.pointer.null? && parent_node.alive?

    w_seed = Godot.create(WorldSeed)
    w_seed.set_name("Dumped_#{pspec.seed_id}")
    w_seed.seed_id = pspec.seed_id
    parent_node.add_child(w_seed)
    w_seed.global_position = feet_pos
    w_seed.rebuild_visuals!
    w_seed.set_linear_velocity(base_vel)
    w_seed
  end

  private def handle_hand_pickup_or_throw_press!(side : Alchemy::HandSide) : Void
    slot = slot_for(side)
    if slot.empty?
      if try_pickup_or_world_interact!(side)
        get_viewport.try(&.set_input_as_handled)
      end
    elsif !slot.is_using
      if @tutorial_gate_policy.active && @tutorial_gate_policy.allow_smart_book_swap && slot.holds_ingredient?
        if (player = find_succ_player) && player.alive?
          if wbook = resolve_world_item(player.get_interact_collider).try(&.godot_as?(WorldPotionomicon))
            if try_smart_swap_to_potionomicon!(side, wbook)
              get_viewport.try(&.set_input_as_handled)
              return
            end
          end
        end
      end
      if slot.holds_seed? && try_plant_held_seed_into_pot!(side)
        get_viewport.try(&.set_input_as_handled)
        return
      end
      if begin_throw_charge!(side)
        get_viewport.try(&.set_input_as_handled)
      end
    end
  end

  private def check_action_or_mouse_edge(
    event : Godot::InputEvent,
    action_name : String,
    fallback_button : Int64,
    pressed : Bool,
  ) : Bool
    if event.as_a?(Godot::InputEventMouseButton)
      return false unless Godot::Input.mouse_mode == Godot::Input::MouseMode::MouseModeCaptured
    end
    if Godot::InputMap.has_action?(action_name)
      return true if InputBindings.consume_action_edge?(event, action_name, pressed)
      return false if InputBindings.custom_kbm?(action_name) || InputBindings.custom_controller?(action_name)
    end
    if mb = event.as_a?(Godot::InputEventMouseButton)
      if mb.get_button_index.value == fallback_button
        return mb.is_pressed == pressed
      end
    end
    false
  end

  private def check_action_or_key_edge(
    event : Godot::InputEvent,
    action_name : String,
    fallback_keycode : Int64,
    pressed : Bool,
  ) : Bool
    if event.as_a?(Godot::InputEventMouseButton)
      return false unless Godot::Input.mouse_mode == Godot::Input::MouseMode::MouseModeCaptured
    end
    if Godot::InputMap.has_action?(action_name)
      return true if InputBindings.consume_action_edge?(event, action_name, pressed)
      return false if InputBindings.custom_kbm?(action_name) || InputBindings.custom_controller?(action_name)
    end
    if ke = event.as_a?(Godot::InputEventKey)
      return false if ke.is_echo
      pkc = ke.get_physical_keycode.value
      kc = ke.get_keycode.value
      if pkc == fallback_keycode || (pkc == 0_i64 && kc == fallback_keycode)
        return ke.is_pressed == pressed
      end
    end
    false
  end

  private def cancel_all_active_actions! : Void
    if @left_slot.is_using
      @left_slot.is_using = false
      @left_slot.orb.try(&.set_shake_held(false, manage_mouse_capture: false))
      @left_slot.demon_orb.try(&.set_jostle_held!(false))
    end
    if @right_slot.is_using
      @right_slot.is_using = false
      @right_slot.orb.try(&.set_shake_held(false, manage_mouse_capture: false))
      @right_slot.demon_orb.try(&.set_jostle_held!(false))
    end
    cancel_throw_charge!(Alchemy::HandSide::Left) if @left_slot.is_charging_throw
    cancel_throw_charge!(Alchemy::HandSide::Right) if @right_slot.is_charging_throw
    end_page_turn_drag!(Alchemy::HandSide::Left) if @left_slot.is_turning_page
    end_page_turn_drag!(Alchemy::HandSide::Right) if @right_slot.is_turning_page
    refresh_hand_z_ordering!
    sync_player_mouse_look_suppression!
  end

  private def sync_player_mouse_look_suppression! : Void
    if player = find_succ_player
      player.mouse_look_suppressed = @external_mouse_look_locked || any_hand_using? || any_hand_turning_page?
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

  private def find_succ_player : SUCC?
    return nil if @pointer.null? || !alive?
    curr : Godot::Node? = get_parent
    while curr && !curr.pointer.null? && curr.alive?
      if p = curr.godot_as?(SUCC)
        return p
      end
      curr = curr.get_parent
    end
    if !@pointer.null? && is_inside_tree && (tree = get_tree)
      if root = tree.get_current_scene
        if direct = root.get_node_or_null("SUCCCharacter").try(&.godot_as?(SUCC))
          return direct if direct.alive?
        end
      end
    end
    nil
  rescue
    nil
  end

  private def player_paused? : Bool
    if p = find_succ_player
      return p.game_state != SUCC::GameState::PLAYING
    end
    false
  end

  # Discovers authored `HandLeft`/`HandRight` (`Sprite2D`), `HoldMarker` (`Marker2D`),
  # and `PivotPoint` (`Marker2D`) nodes from `res://scenes/player_hands.tscn`, caching
  # bottom-left / bottom-right offsets so window resizing keeps the forearms docked cleanly.
  private def cache_hand_rig_nodes! : Void
    return if @pointer.null? || !alive?

    if hl = get_node_or_null("HandLeft").try(&.godot_as?(Godot::Sprite2D))
      @left_hand_sprite = hl
      pos = hl.get_position
      sc = hl.get_scale
      rot = hl.get_rotation.to_f32
      @left_hand_corner_offset = Vector2.new(pos.x, pos.y - AUTHORED_REF_HEIGHT)
      @left_hand_scale = sc
      @left_hand_base_rot = rot
      if hm = hl.get_node_or_null("HoldMarker").try(&.godot_as?(Godot::Marker2D))
        @left_hold_marker = hm
        @left_marker_local = hm.get_position
      end
      if pm = hl.get_node_or_null("PivotPoint").try(&.godot_as?(Godot::Marker2D))
        @left_pivot_marker = pm
        @left_pivot_local = pm.get_position
      end
      tex = hl.get_texture
      if !tex.pointer.null? && tex.alive?
        @left_tex_width = Math.max(tex.get_width.to_f32, 16.0_f32)
        @left_tex_height = Math.max(tex.get_height.to_f32, 16.0_f32)
        @left_arm_height = @left_tex_height * sc.y.abs
      end
      scaled_m = Vector2.new(@left_marker_local.x * sc.x, @left_marker_local.y * sc.y).rotated(rot)
      @left_slot.marker_corner_offset = @left_hand_corner_offset + scaled_m
    end

    if hr = get_node_or_null("HandRight").try(&.godot_as?(Godot::Sprite2D))
      @right_hand_sprite = hr
      pos = hr.get_position
      sc = hr.get_scale
      rot = hr.get_rotation.to_f32
      @right_hand_corner_offset = Vector2.new(pos.x - AUTHORED_REF_WIDTH, pos.y - AUTHORED_REF_HEIGHT)
      @right_hand_scale = sc
      @right_hand_base_rot = rot
      if hm = hr.get_node_or_null("HoldMarker").try(&.godot_as?(Godot::Marker2D))
        @right_hold_marker = hm
        @right_marker_local = hm.get_position
      end
      if pm = hr.get_node_or_null("PivotPoint").try(&.godot_as?(Godot::Marker2D))
        @right_pivot_marker = pm
        @right_pivot_local = pm.get_position
      end
      tex = hr.get_texture
      if !tex.pointer.null? && tex.alive?
        @right_tex_width = Math.max(tex.get_width.to_f32, 16.0_f32)
        @right_tex_height = Math.max(tex.get_height.to_f32, 16.0_f32)
        @right_arm_height = @right_tex_height * sc.y.abs
      end
      scaled_m = Vector2.new(@right_marker_local.x * sc.x, @right_marker_local.y * sc.y).rotated(rot)
      @right_slot.marker_corner_offset = @right_hand_corner_offset + scaled_m
    end
  end

  def rest_hand_position(side : Alchemy::HandSide, vp_sz : Vector2 = current_viewport_size) : Vector2
    if side == Alchemy::HandSide::Left
      Vector2.new(@left_hand_corner_offset.x, vp_sz.y + @left_hand_corner_offset.y + @tutorial_hand_y_offset)
    else
      Vector2.new(vp_sz.x + @right_hand_corner_offset.x, vp_sz.y + @right_hand_corner_offset.y + @tutorial_hand_y_offset)
    end
  end

  def rest_hold_marker_position(side : Alchemy::HandSide, vp_sz : Vector2 = current_viewport_size) : Vector2
    m = slot_for(side).rest_hold_marker_position(vp_sz)
    Vector2.new(m.x, m.y + @tutorial_hand_y_offset)
  end

  def rest_pivot_position(side : Alchemy::HandSide, vp_sz : Vector2 = current_viewport_size) : Vector2
    is_left = (side == Alchemy::HandSide::Left)
    rest_hand = rest_hand_position(side, vp_sz)
    sc = is_left ? @left_hand_scale : @right_hand_scale
    base_rot = is_left ? @left_hand_base_rot : @right_hand_base_rot
    piv_local = is_left ? @left_pivot_local : @right_pivot_local
    p_scaled = Vector2.new(piv_local.x * sc.x, piv_local.y * sc.y)
    rest_hand + p_scaled.rotated(base_rot)
  end

  # Returns the live 2D position of `side`'s `HoldMarker` in `PlayerHands` coordinates.
  def current_hold_marker_position(side : Alchemy::HandSide, vp_sz : Vector2 = current_viewport_size) : Vector2
    spr = hand_sprite_for(side)
    hm = hold_marker_for(side)
    if spr && hm && !spr.pointer.null? && spr.alive? && !hm.pointer.null? && hm.alive? && !Godot.editor_hint?
      return spr.get_transform * hm.get_position
    end

    slot = slot_for(side)
    ratio = slot.is_charging_throw ? compute_charge_ratio(slot.charge_elapsed) : 0.0_f32
    wind_off, wind_rot = compute_windup_pose(side, ratio, slot.windup_phase)
    raw_offset, extra_rot, is_orb = active_hand_drive(side, wind_off, wind_rot)
    _hand_pos, marker_pos, _pivot_pos, _hand_rot, _delta_rot = solve_soft_pivot_hand_pose(side, raw_offset, extra_rot, is_orb, vp_sz)
    marker_pos
  end

  # Returns the live 2D position of `side`'s `PivotPoint` in `PlayerHands` coordinates.
  def current_pivot_position(side : Alchemy::HandSide, vp_sz : Vector2 = current_viewport_size) : Vector2
    spr = hand_sprite_for(side)
    pm = pivot_marker_for(side)
    if spr && pm && !spr.pointer.null? && spr.alive? && !pm.pointer.null? && pm.alive? && !Godot.editor_hint?
      return spr.get_transform * pm.get_position
    end

    slot = slot_for(side)
    ratio = slot.is_charging_throw ? compute_charge_ratio(slot.charge_elapsed) : 0.0_f32
    wind_off, wind_rot = compute_windup_pose(side, ratio, slot.windup_phase)
    raw_offset, extra_rot, is_orb = active_hand_drive(side, wind_off, wind_rot)
    _hand_pos, _marker_pos, pivot_pos, _hand_rot, _delta_rot = solve_soft_pivot_hand_pose(side, raw_offset, extra_rot, is_orb, vp_sz)
    pivot_pos
  end

  private def wrap_angle_pi(angle : Float32) : Float32
    Math.atan2(Math.sin(angle), Math.cos(angle)).to_f32
  end

  private def active_hand_drive(
    side : Alchemy::HandSide,
    wind_off : Vector2,
    wind_rot : Float32,
  ) : Tuple(Vector2, Float32, Bool)
    slot = slot_for(side)
    if slot.holds_orb? && (orb = slot.orb)
      {orb.hand_offset + wind_off, orb.hand_rotation_rad * 0.62_f32 + wind_rot, true}
    elsif slot.holds_demon_orb? && (dorb = slot.demon_orb)
      {dorb.hand_offset + wind_off, dorb.hand_rotation_rad * 0.62_f32 + wind_rot, true}
    else
      {slot.drag_offset + wind_off, wind_rot, false}
    end
  end

  # Solves `(hand_pos, marker_pos, pivot_pos, hand_rot, delta_rot)` using `PivotPoint`
  # as a soft rotational origin:
  # - `PivotPoint` drifts gently within a `25%` arm-height radius around `rest_pivot_position`
  #   so forearm rotation dominates over translation during shaking and near/mid dragging.
  # - When an ingredient is dragged far across the screen past forearm reach `L`, `PivotPoint`
  #   smoothly catches up below the bottom of the screen so `HoldMarker` stays locked to the item.
  private def solve_soft_pivot_hand_pose(
    side : Alchemy::HandSide,
    raw_offset : Vector2,
    extra_wrist_rot : Float32,
    is_orb_mode : Bool,
    vp_sz : Vector2,
  ) : Tuple(Vector2, Vector2, Vector2, Float32, Float32)
    is_left = (side == Alchemy::HandSide::Left)
    hand_scale = is_left ? @left_hand_scale : @right_hand_scale
    base_rot = is_left ? @left_hand_base_rot : @right_hand_base_rot
    hold_local = is_left ? @left_marker_local : @right_marker_local
    pivot_local = is_left ? @left_pivot_local : @right_pivot_local
    arm_height = is_left ? @left_arm_height : @right_arm_height
    tex_w = is_left ? @left_tex_width : @right_tex_width
    tex_h = is_left ? @left_tex_height : @right_tex_height

    rest_hand = rest_hand_position(side, vp_sz)
    h_scaled = Vector2.new(hold_local.x * hand_scale.x, hold_local.y * hand_scale.y)
    p_scaled = Vector2.new(pivot_local.x * hand_scale.x, pivot_local.y * hand_scale.y)

    p_origin = rest_hand + p_scaled.rotated(base_rot)
    h_rest = rest_hand + h_scaled.rotated(base_rot)
    v_arm_base = h_rest - p_origin
    base_arm_angle = Math.atan2(v_arm_base.y, v_arm_base.x).to_f32

    # 1. Soft guide pivot within `pivot_play_radius_ratio * arm_height` around `p_origin`
    play_radius = Math.max(arm_height * @pivot_play_radius_ratio.clamp(0.05_f32, 0.85_f32), 8.0_f32)
    guide_delta = raw_offset * @pivot_soft_follow.clamp(0.0_f32, 0.50_f32)
    if guide_delta.length > play_radius
      guide_delta = guide_delta.normalized * play_radius
    end
    p_guide = p_origin + guide_delta

    # 2. Forearm rotation from `p_guide` toward `target_h` (+ extra shake/windup wrist rotation)
    target_h = h_rest + raw_offset
    aim_vec = target_h - p_guide
    aim_delta_rot = if aim_vec.length_squared > 1.0_f32
                      wrap_angle_pi(Math.atan2(aim_vec.y, aim_vec.x).to_f32 - base_arm_angle)
                    else
                      0.0_f32
                    end

    deg2rad = Math::PI.to_f32 / 180.0_f32
    inward_lim = @max_inward_pivot_deg.clamp(10.0_f32, 80.0_f32) * deg2rad
    outward_lim = @max_outward_pivot_deg.clamp(10.0_f32, 70.0_f32) * deg2rad
    min_rot = is_left ? -outward_lim : -inward_lim
    max_rot = is_left ? inward_lim : outward_lim

    delta_rot = (aim_delta_rot + extra_wrist_rot).clamp(min_rot, max_rot)
    hand_rot = base_rot + delta_rot
    v_arm = v_arm_base.rotated(delta_rot)

    # 3. Soft arc deadzone + smooth catch-up when pulled past forearm reach `L`
    h_arc = p_guide + v_arm
    deficit = target_h - h_arc
    def_len = deficit.length
    catchup = if is_orb_mode
                0.35_f32
              elsif def_len <= 0.001_f32
                0.0_f32
              else
                t = Math.min(1.0_f32, def_len / 90.0_f32)
                0.20_f32 + 0.80_f32 * (t * t)
              end

    pivot_pos = p_guide + deficit * catchup
    marker_pos = pivot_pos + v_arm

    # 4. Horizontal screen bounds & rotated two-corner forearm cut-bottom-edge guard
    pad_x = Alchemy::HandSlot::ICON_HALF * 0.5_f32
    min_mx = pad_x
    max_mx = Math.max(min_mx, vp_sz.x - pad_x)
    if marker_pos.x < min_mx || marker_pos.x > max_mx
      clamped_mx = marker_pos.x.clamp(min_mx, max_mx)
      dx_fix = clamped_mx - marker_pos.x
      marker_pos = Vector2.new(clamped_mx, marker_pos.y)
      pivot_pos = Vector2.new(pivot_pos.x + dx_fix, pivot_pos.y)
    end

    c1_scaled = Vector2.new(-tex_w * 0.40_f32 * hand_scale.x, tex_h * 0.50_f32 * hand_scale.y)
    c2_scaled = Vector2.new(0.0_f32, tex_h * 0.50_f32 * hand_scale.y)
    c1_dy = (c1_scaled - h_scaled).rotated(hand_rot).y
    c2_dy = (c2_scaled - h_scaled).rotated(hand_rot).y
    min_cut_dy = Math.min(c1_dy, c2_dy)

    min_my = Math.max(pad_x, vp_sz.y + 4.0_f32 - min_cut_dy)
    max_my = Math.max(min_my, vp_sz.y - 20.0_f32)
    if marker_pos.y < min_my || marker_pos.y > max_my
      clamped_my = marker_pos.y.clamp(min_my, max_my)
      dy_fix = clamped_my - marker_pos.y
      marker_pos = Vector2.new(marker_pos.x, clamped_my)
      pivot_pos = Vector2.new(pivot_pos.x, pivot_pos.y + dy_fix)
    end

    hand_pos = pivot_pos - p_scaled.rotated(hand_rot)
    {hand_pos, marker_pos, pivot_pos, hand_rot, delta_rot}
  end

  private def refresh_hand_z_ordering! : Void
    return if @pointer.null? || !alive?

    left_z = 1_i64
    right_z = 3_i64
    if @left_slot.is_using
      right_z = 1_i64
      left_z = 5_i64
    elsif @right_slot.is_using
      left_z = 1_i64
      right_z = 5_i64
    end

    @left_hand_sprite.try { |s| s.set_z_index(left_z) if !s.pointer.null? && s.alive? }
    @left_card_root.try { |c| c.set_z_index(left_z + 1_i64) if !c.pointer.null? && c.alive? }
    @left_slot.orb.try { |o| o.set_z_index(left_z + 1_i64) if !o.pointer.null? && o.alive? }
    @left_slot.demon_orb.try { |o| o.set_z_index(left_z + 1_i64) if !o.pointer.null? && o.alive? }

    @right_hand_sprite.try { |s| s.set_z_index(right_z) if !s.pointer.null? && s.alive? }
    @right_card_root.try { |c| c.set_z_index(right_z + 1_i64) if !c.pointer.null? && c.alive? }
    @right_slot.orb.try { |o| o.set_z_index(right_z + 1_i64) if !o.pointer.null? && o.alive? }
    @right_slot.demon_orb.try { |o| o.set_z_index(right_z + 1_i64) if !o.pointer.null? && o.alive? }
  end

  private def build_hud_overlay! : Void
    return if @pointer.null? || !alive?

    # Non-text 4x4 center crosshair dot (all action/helper text labels intentionally omitted)
    reticle = Godot.create(Godot::ColorRect)
    reticle.set_name("CenterReticle")
    reticle.set_mouse_filter(Godot::Control::MouseFilter::MouseFilterIgnore)
    reticle.set_color(Color.new(1.0_f32, 1.0_f32, 1.0_f32, 0.72_f32))
    reticle.set_anchors_preset(Godot::Control::LayoutPreset::PresetCenter)
    reticle.set_offset(0_i64, -2.0_f64)
    reticle.set_offset(1_i64, -2.0_f64)
    reticle.set_offset(2_i64, 2.0_f64)
    reticle.set_offset(3_i64, 2.0_f64)
    reticle.set_z_index(10_i64)
    add_child(reticle)

    @left_card_root, @left_card_tex, @left_charge_bg, @left_charge_fill = create_hand_widgets!("LeftHand")
    @right_card_root, @right_card_tex, @right_charge_bg, @right_charge_fill = create_hand_widgets!("RightHand")
    ensure_potionomicon_overlay!
    ensure_discovery_popup!

    refresh_hand_z_ordering!
    update_hand_card_visual!(Alchemy::HandSide::Left)
    update_hand_card_visual!(Alchemy::HandSide::Right)
  end

  private def create_hand_widgets!(prefix : String) : Tuple(Godot::Control, Godot::TextureRect, Godot::ColorRect, Godot::ColorRect)
    sz = Alchemy::HandSlot::ICON_SIZE
    half = Alchemy::HandSlot::ICON_HALF

    card = Godot.create(Godot::Control)
    card.set_name("#{prefix}Card")
    card.set_mouse_filter(Godot::Control::MouseFilter::MouseFilterIgnore)
    card.set_size(Vector2.new(sz, sz))
    card.set_pivot_offset(Vector2.new(half, half))
    card.set_visible(false)
    add_child(card)

    tex_rect = Godot.create(Godot::TextureRect)
    tex_rect.set_name("Icon")
    tex_rect.set_mouse_filter(Godot::Control::MouseFilter::MouseFilterIgnore)
    tex_rect.set_position(Vector2.zero)
    tex_rect.set_size(Vector2.new(sz, sz))
    tex_rect.call("set_expand_mode", 1_i64)  # EXPAND_IGNORE_SIZE
    tex_rect.call("set_stretch_mode", 5_i64) # STRETCH_KEEP_ASPECT_CENTERED
    tex_rect.call("set_texture_filter", 1_i64)
    card.add_child(tex_rect)

    charge_bg = Godot.create(Godot::ColorRect)
    charge_bg.set_name("#{prefix}ChargeBg")
    charge_bg.set_mouse_filter(Godot::Control::MouseFilter::MouseFilterIgnore)
    charge_bg.set_color(Color.new(0.08_f32, 0.10_f32, 0.14_f32, 0.80_f32))
    charge_bg.set_size(Vector2.new(140.0_f32, 10.0_f32))
    charge_bg.set_z_index(10_i64)
    charge_bg.set_visible(false)
    add_child(charge_bg)

    charge_fill = Godot.create(Godot::ColorRect)
    charge_fill.set_name("Fill")
    charge_fill.set_mouse_filter(Godot::Control::MouseFilter::MouseFilterIgnore)
    charge_fill.set_color(Color.new(0.98_f32, 0.76_f32, 0.22_f32, 0.95_f32))
    charge_fill.set_position(Vector2.new(2.0_f32, 2.0_f32))
    charge_fill.set_size(Vector2.new(0.0_f32, 6.0_f32))
    charge_bg.add_child(charge_fill)

    {card, tex_rect, charge_bg, charge_fill}
  end

  private def update_hand_card_visual!(side : Alchemy::HandSide) : Void
    return if @pointer.null? || !alive?
    slot = slot_for(side)
    card = side == Alchemy::HandSide::Left ? @left_card_root : @right_card_root
    tex_rect = side == Alchemy::HandSide::Left ? @left_card_tex : @right_card_tex
    refresh_hand_z_ordering!

    if card && tex_rect
      base_sz = Alchemy::HandSlot::ICON_SIZE
      if slot.holds_ingredient? && (spec = slot.ingredient)
        card.set_visible(true)
        ing_def = IngredientList.load_master.find(spec.id)
        if prof = (ing_def.try(&.effective_flask_profile) || spec.flask_profile)
          pad = (FLASK_HUD_ICON_SIZE - base_sz) * 0.5_f32
          tex_rect.set_position(Vector2.new(-pad, -pad))
          tex_rect.set_size(Vector2.new(FLASK_HUD_ICON_SIZE, FLASK_HUD_ICON_SIZE))
          front_tex = prof.resolve_front_texture || ing_def.try(&.effective_texture)
          tex_rect.set_texture(front_tex) if front_tex

          snap = slot.flask_liquid_state.snapshot
          mat = side == Alchemy::HandSide::Left ? @left_flask_mat : @right_flask_mat
          if mat.nil? || mat.not_nil!.pointer.null? || !mat.not_nil!.alive?
            mat = Alchemy::PotionFlasks.build_shader_material(prof, snap, container_tilt: 0.0_f32, auto_slosh: 0.12_f32)
            if side == Alchemy::HandSide::Left
              @left_flask_mat = mat
            else
              @right_flask_mat = mat
            end
          else
            Alchemy::PotionFlasks.configure_static_material!(mat.not_nil!, prof)
            Alchemy::PotionFlasks.sync_shader_material!(mat.not_nil!, prof, snap, container_tilt: 0.0_f32, auto_slosh: 0.12_f32)
          end
          tex_rect.set_material(mat)
        else
          tex_rect.set_material(nil)
          tex_rect.set_position(Vector2.zero)
          tex_rect.set_size(Vector2.new(base_sz, base_sz))
          tex = ing_def.try(&.effective_texture) ||
                Alchemy::PlaceholderTextures.for_color(spec.id, spec.color, 32)
          tex_rect.set_texture(tex) if tex
        end
      elsif slot.holds_potionomicon? && !slot.book_open
        card.set_visible(true)
        tex_rect.set_material(nil)
        pad = (POTIONOMICON_HUD_ICON_SIZE - base_sz) * 0.5_f32
        tex_rect.set_position(Vector2.new(-pad, -pad))
        tex_rect.set_size(Vector2.new(POTIONOMICON_HUD_ICON_SIZE, POTIONOMICON_HUD_ICON_SIZE))
        if btex = WorldPotionomicon.load_book_texture
          tex_rect.set_texture(btex)
        end
      elsif slot.holds_seed? && (seed_spec = slot.seed)
        card.set_visible(true)
        tex_rect.set_material(nil)
        tex_rect.set_position(Vector2.zero)
        tex_rect.set_size(Vector2.new(base_sz, base_sz))
        pdef = PlantList.load_master.find(seed_spec.id) || PlantList.load_master.find_by_seed_id(seed_spec.seed_id)
        stex = pdef.try(&.effective_seed_texture) ||
               Alchemy.load_default_seed_texture_for(seed_spec.seed_id) ||
               Alchemy::PlaceholderTextures.for_color(seed_spec.seed_id, seed_spec.seed_color, 32)
        tex_rect.set_texture(stex) if stex
      else
        tex_rect.set_material(nil)
        card.set_visible(false)
      end
      card.set_modulate(@current_light_modulate) if @has_light_sample
    end

    update_hand_and_item_transforms!(side, 0.0_f32)
  end

  private def update_hand_and_item_transforms!(
    side : Alchemy::HandSide,
    charge_ratio : Float32,
    vp_sz : Vector2 = current_viewport_size,
  ) : Void
    slot = slot_for(side)
    wind_off, wind_rot = compute_windup_pose(side, charge_ratio, slot.windup_phase)
    raw_offset, extra_rot, is_orb = active_hand_drive(side, wind_off, wind_rot)
    hand_pos, marker_pos, _pivot_pos, hand_rot, item_rot = solve_soft_pivot_hand_pose(side, raw_offset, extra_rot, is_orb, vp_sz)

    if !@pointer.null? && alive?
      if (spr = hand_sprite_for(side)) && !spr.pointer.null? && spr.alive? && !Godot.editor_hint?
        spr.set_position(hand_pos)
        spr.set_rotation(hand_rot.to_f64)
        if (hm = hold_marker_for(side)) && !hm.pointer.null? && hm.alive?
          marker_pos = spr.get_transform * hm.get_position
        end
      end
    end

    # Single authoritative per-frame transform write to `PotionOrb` / `HeldDemonOrb` (both headless & live SceneTree)
    if slot.holds_orb? && (orb = slot.orb)
      orb.sync_to_hold_marker!(marker_pos, item_rot)
    elsif slot.holds_demon_orb? && (dorb = slot.demon_orb)
      dorb.sync_to_hold_marker!(marker_pos, item_rot)
    end

    return if @pointer.null? || !alive?

    if card = (side == Alchemy::HandSide::Left ? @left_card_root : @right_card_root)
      if slot.holds_ingredient? || slot.holds_seed? || (slot.holds_potionomicon? && !slot.book_open)
        half = Alchemy::HandSlot::ICON_HALF
        card.set_position(Vector2.new(marker_pos.x - half, marker_pos.y - half))
        card.set_rotation(item_rot.to_f64)
      end
    end

    c_bg = side == Alchemy::HandSide::Left ? @left_charge_bg : @right_charge_bg
    c_fill = side == Alchemy::HandSide::Left ? @left_charge_fill : @right_charge_fill
    if c_bg && c_fill
      if slot.is_charging_throw && charge_ratio > 0.01_f32
        c_bg.set_visible(true)
        rest_m = rest_hold_marker_position(side, vp_sz)
        bar_x = (rest_m.x - 70.0_f32).clamp(16.0_f32, Math.max(16.0_f32, vp_sz.x - 156.0_f32))
        c_bg.set_position(Vector2.new(bar_x, vp_sz.y - 26.0_f32))
        c_fill.set_size(Vector2.new(136.0_f32 * charge_ratio, 6.0_f32))
        col = Color.new(
          (0.35_f32 + 0.65_f32 * charge_ratio).clamp(0.0_f32, 1.0_f32),
          (0.92_f32 - 0.55_f32 * charge_ratio).clamp(0.0_f32, 1.0_f32),
          0.22_f32,
          0.95_f32
        )
        c_fill.set_color(col)
      else
        c_bg.set_visible(false)
      end
    end
  end
end
