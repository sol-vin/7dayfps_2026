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
    Empty      = 0
    Orb        = 1
    Ingredient = 2
  end

  class HandSlot
    CARD_WIDTH     = 148.0_f32
    CARD_HEIGHT    = 148.0_f32
    CARD_MARGIN_X  =  96.0_f32
    CARD_MARGIN_Y  =  64.0_f32

    getter side : HandSide
    property kind : HeldItemKind = HeldItemKind::Empty
    property ingredient : IngredientSpec? = nil
    property orb : PotionOrb? = nil

    property is_using : Bool = false
    property drag_offset : Godot::Vector2 = Godot::Vector2.zero
    property drag_vel : Godot::Vector2 = Godot::Vector2.zero

    property is_charging_throw : Bool = false
    property charge_elapsed : Float32 = 0.0_f32
    property windup_phase : Float32 = 0.0_f32

    def initialize(@side : HandSide)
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

    def clear_item! : Void
      @kind = HeldItemKind::Empty
      @ingredient = nil
      @orb = nil
      @is_using = false
      @drag_offset = Godot::Vector2.zero
      @drag_vel = Godot::Vector2.zero
      @is_charging_throw = false
      @charge_elapsed = 0.0_f32
      @windup_phase = 0.0_f32
    end

    def resting_card_position(viewport_size : Godot::Vector2) : Godot::Vector2
      x = if @side == HandSide::Left
            CARD_MARGIN_X
          else
            viewport_size.x - CARD_MARGIN_X - CARD_WIDTH
          end
      y = viewport_size.y - CARD_MARGIN_Y - CARD_HEIGHT
      Godot::Vector2.new(x, y)
    end

    def current_card_center(viewport_size : Godot::Vector2, windup_offset : Godot::Vector2 = Godot::Vector2.zero) : Godot::Vector2
      base = resting_card_position(viewport_size)
      Godot::Vector2.new(
        base.x + @drag_offset.x + windup_offset.x + CARD_WIDTH * 0.5_f32,
        base.y + @drag_offset.y + windup_offset.y + CARD_HEIGHT * 0.5_f32
      )
    end
  end
end

@[Tool]
node PlayerHands < Control do
  POTION_ORB_SCENE_PATH = "res://scenes/potion_orb.tscn"

  signal item_picked_up(hand_side : Int64, item_id : String)
  signal item_thrown(hand_side : Int64, item_id : String, launch_speed : Float64)
  signal ingredient_fed_to_orb(from_hand_side : Int64, ingredient_id : String)
  signal secondary_used(hand_side : Int64, item_id : String)
  signal potion_extracted_to_hand(target_hand_side : Int64, ingredient_id : String)
  signal potion_dumped_at_feet(ingredient_id : String)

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

  getter left_slot : Alchemy::HandSlot = Alchemy::HandSlot.new(Alchemy::HandSide::Left)
  getter right_slot : Alchemy::HandSlot = Alchemy::HandSlot.new(Alchemy::HandSide::Right)
  getter last_extracted_to_hand_id : String? = nil
  getter last_dumped_at_feet_id : String? = nil
  getter last_dumped_world_item : WorldIngredient? = nil

  @left_card_root : Godot::Control? = nil
  @left_card_tex : Godot::TextureRect? = nil
  @left_card_label : Godot::Label? = nil
  @left_charge_bg : Godot::ColorRect? = nil
  @left_charge_fill : Godot::ColorRect? = nil

  @right_card_root : Godot::Control? = nil
  @right_card_tex : Godot::TextureRect? = nil
  @right_card_label : Godot::Label? = nil
  @right_charge_bg : Godot::ColorRect? = nil
  @right_charge_fill : Godot::ColorRect? = nil

  @aim_prompt_label : Godot::Label? = nil
  @orb_status_label : Godot::Label? = nil

  def slot_for(side : Alchemy::HandSide) : Alchemy::HandSlot
    side == Alchemy::HandSide::Left ? @left_slot : @right_slot
  end

  def any_hand_using? : Bool
    @left_slot.is_using || @right_slot.is_using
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
    end
    build_hud_overlay! unless Godot.editor_hint?
    set_process(!Godot.editor_hint?)
    set_process_input(!Godot.editor_hint?)
  end

  # Equips an ingredient directly into `side` (returns `false` if hand is already occupied).
  def equip_ingredient!(side : Alchemy::HandSide, spec : Alchemy::IngredientSpec) : Bool
    slot = slot_for(side)
    return false unless slot.empty?
    slot.kind = Alchemy::HeldItemKind::Ingredient
    slot.ingredient = spec
    slot.drag_offset = Vector2.zero
    slot.drag_vel = Vector2.zero
    update_hand_card_visual!(side)
    if !@pointer.null? && alive?
      emit(item_picked_up, side.value, spec.id)
    end
    true
  end

  def equip_ingredient_id!(side : Alchemy::HandSide, ingredient_id : String) : Bool
    if spec = IngredientList.load_master.find_spec(ingredient_id)
      equip_ingredient!(side, spec)
    else
      false
    end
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
      if Godot::ResourceLoader.exists(POTION_ORB_SCENE_PATH)
        if packed = Godot::ResourceLoader.load(POTION_ORB_SCENE_PATH).godot_as?(Godot::PackedScene)
          inst_node = packed.instantiate
          orb = inst_node.godot_as?(PotionOrb)
        end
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
    update_hand_card_visual!(side)

    if !@pointer.null? && alive?
      emit(item_picked_up, side.value, "potion_orb")
    end
    resolved_orb
  end

  # Starts primary Use (`Q` Left / `E` Right) on `side`.
  def begin_use!(side : Alchemy::HandSide) : Bool
    slot = slot_for(side)
    return false if slot.empty? || slot.is_using

    # Cancel any in-progress throw windup on this hand
    if slot.is_charging_throw
      cancel_throw_charge!(side)
    end

    slot.is_using = true
    if slot.holds_orb?
      slot.orb.try(&.set_shake_held(true, manage_mouse_capture: false))
    end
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
    elsif slot.holds_ingredient?
      base = slot.resting_card_position(viewport_size)
      min_dx = -base.x
      max_dx = viewport_size.x - Alchemy::HandSlot::CARD_WIDTH - base.x
      min_dy = -base.y
      max_dy = viewport_size.y - Alchemy::HandSlot::CARD_HEIGHT - base.y

      nx = (slot.drag_offset.x + dx).clamp(min_dx, max_dx)
      ny = (slot.drag_offset.y + dy).clamp(min_dy, max_dy)
      slot.drag_offset = Vector2.new(nx, ny)
      slot.drag_vel = Vector2.zero

      # Update hover anticipation on opposite hand's PotionOrb if present
      opp = slot_for(side.opposite)
      if opp.holds_orb? && (opp_orb = opp.orb)
        center = slot.current_card_center(viewport_size)
        hovering = opp_orb.screen_drop_rect(viewport_size).has_point(center)
        opp_orb.set_ingredient_hover!(hovering)
      end
      update_hand_card_visual!(side)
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
    elsif slot.holds_ingredient? && (ing_spec = slot.ingredient)
      opp = slot_for(side.opposite)
      if opp.holds_orb? && (opp_orb = opp.orb)
        opp_orb.set_ingredient_hover!(false)
        center = slot.current_card_center(viewport_size)
        if opp_orb.screen_drop_rect(viewport_size).has_point(center)
          opp_orb.feed_recipe_ingredient(ing_spec)
          slot.clear_item!
          consumed = true
          update_hand_card_visual!(side)
          if !@pointer.null? && alive?
            emit(ingredient_fed_to_orb, side.value, ing_spec.id)
          end
        end
      end
    end

    sync_player_mouse_look_suppression!
    consumed
  end

  # Triggers Secondary Use (`TAB` Left / `R` Right) on `side`.
  # When dumping a `PotionOrb` containing a brewed potion/byproduct result:
  # - If the opposite hand is empty, equips the potion result directly into that empty hand!
  # - If both hands are full, spawns the potion result on the ground at the player's feet!
  def trigger_secondary_use!(side : Alchemy::HandSide) : Bool
    slot = slot_for(side)
    return false if slot.empty?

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
            equip_ingredient!(opp_side, res_spec)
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
    slot = slot_for(side)
    return false if slot.empty? || slot.is_using || slot.is_charging_throw
    slot.is_charging_throw = true
    slot.charge_elapsed = 0.0_f32
    slot.windup_phase = 0.0_f32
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
    end
    ratio
  end

  def cancel_throw_charge!(side : Alchemy::HandSide) : Void
    slot = slot_for(side)
    slot.is_charging_throw = false
    slot.charge_elapsed = 0.0_f32
    slot.windup_phase = 0.0_f32
    if slot.holds_orb? && (orb = slot.orb)
      orb.external_windup_offset = Vector2.zero
      orb.external_windup_rot = 0.0_f32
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
    launch_speed = compute_launch_speed(ratio)
    item_id = ""

    if slot.holds_orb? && (orb = slot.orb)
      item_id = "potion_orb"
      orb.set_shake_held(false, manage_mouse_capture: false)
      orb.external_windup_offset = Vector2.zero
      orb.external_windup_rot = 0.0_f32
      snap = orb.export_snapshot(extra_agitation: 0.18_f32 + ratio * 0.85_f32)

      spawn_dropped_world_orb!(side, snap, launch_speed, ratio)
      if !orb.pointer.null? && orb.alive?
        orb.queue_free
      end
    elsif slot.holds_ingredient? && (spec = slot.ingredient)
      item_id = spec.id
      spawn_dropped_world_ingredient!(side, spec, launch_speed, ratio)
    end

    slot.clear_item!
    update_hand_card_visual!(side)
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

    # 1. Mouse Buttons: LMB (1) -> Left Hand, RMB (2) -> Right Hand
    if mb = event.as_a?(Godot::InputEventMouseButton)
      btn = mb.get_button_index.value
      if btn == 1_i64 || btn == 2_i64
        return unless Godot::Input.mouse_mode == Godot::Input::MouseMode::MouseModeCaptured
        side = btn == 1_i64 ? Alchemy::HandSide::Left : Alchemy::HandSide::Right
        slot = slot_for(side)

        if mb.is_pressed
          if slot.empty?
            if try_pickup_or_world_interact!(side)
              get_viewport.try(&.set_input_as_handled)
            end
          elsif !slot.is_using
            if begin_throw_charge!(side)
              get_viewport.try(&.set_input_as_handled)
            end
          end
        else
          if slot.is_charging_throw
            release_throw_charge!(side)
            get_viewport.try(&.set_input_as_handled)
          end
        end
        return
      end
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
    end

    if check_action_or_key_edge(event, "use_secondary_right", 82_i64, pressed: true)
      if trigger_secondary_use!(Alchemy::HandSide::Right)
        get_viewport.try(&.set_input_as_handled)
      end
      return
    end

    # 4. Mouse Motion while Q or E is held
    if (mm = event.as_a?(Godot::InputEventMouseMotion)) && any_hand_using?
      rel = mm.get_relative
      dx = rel.x.to_f32
      dy = rel.y.to_f32
      vp_sz = current_viewport_size
      feed_use_mouse_delta!(Alchemy::HandSide::Left, dx, dy, vp_sz) if @left_slot.is_using
      feed_use_mouse_delta!(Alchemy::HandSide::Right, dx, dy, vp_sz) if @right_slot.is_using
      get_viewport.try(&.set_input_as_handled)
    end
  end

  def _process(delta : Float64) : Void
    return if Godot.editor_hint?
    dt = delta.to_f32
    return if dt <= 0.0_f32

    if player_paused?
      cancel_all_active_actions!
      return
    end

    step_hand_slot!(Alchemy::HandSide::Left, dt)
    step_hand_slot!(Alchemy::HandSide::Right, dt)
    update_hud_prompts!
  end

  private def step_hand_slot!(side : Alchemy::HandSide, dt : Float32) : Void
    slot = slot_for(side)
    clamped_dt = Math.min(dt, 0.05_f32)

    ratio = 0.0_f32
    if slot.is_charging_throw
      ratio = advance_throw_charge!(side, dt)
    end

    # Smooth critically-damped return spring for unconsumed dragged ingredient cards
    if slot.holds_ingredient? && !slot.is_using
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

    update_hand_card_transform!(side, ratio)
  end

  private def try_pickup_or_world_interact!(side : Alchemy::HandSide) : Bool
    player = find_succ_player
    return false unless player && player.alive?

    raw_col = player.get_interact_collider
    if target = resolve_world_item(raw_col)
      if world_orb = target.godot_as?(WorldPotionOrb)
        snap = world_orb.brew_snapshot
        if equip_orb!(side, snap)
          world_orb.queue_free
          return true
        end
      elsif world_ing = target.godot_as?(WorldIngredient)
        spec = world_ing.resolved_spec
        if equip_ingredient!(side, spec)
          world_ing.queue_free
          return true
        end
      end
    end

    # Empty-hand click on a non-pickup world `Interactable` (e.g. `InteractButton`)
    player.trigger_interact
  end

  private def resolve_world_item(node : Godot::Node?) : Godot::Node?
    curr = node
    while curr && !curr.pointer.null? && curr.alive?
      if curr.godot_as?(WorldPotionOrb) || curr.godot_as?(WorldIngredient)
        return curr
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
    w_orb.set_linear_velocity(vel)
    spin_dir = side == Alchemy::HandSide::Left ? 1.0_f32 : -1.0_f32
    w_orb.set_angular_velocity(Vector3.new(-2.2_f32 * charge_ratio, spin_dir * 1.8_f32, spin_dir * 3.5_f32 * charge_ratio))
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

    vel = player_vel + fwd * launch_speed + Vector3.new(0.0_f32, @throw_upward_lob * charge_ratio, 0.0_f32)
    w_ing.set_linear_velocity(vel)
    spin_dir = side == Alchemy::HandSide::Left ? 1.0_f32 : -1.0_f32
    w_ing.set_angular_velocity(Vector3.new(-3.0_f32 * charge_ratio, spin_dir * 2.5_f32, spin_dir * 4.0_f32 * charge_ratio))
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
    w_ing.set_linear_velocity(base_vel)
    w_ing
  end

  private def check_action_or_key_edge(
    event : Godot::InputEvent,
    action_name : String,
    fallback_keycode : Int64,
    pressed : Bool,
  ) : Bool
    if Godot::InputMap.has_action?(action_name)
      if pressed
        return true if event.is_action_pressed(action_name, false, false)
      else
        return true if event.is_action_released(action_name, false)
      end
    end
    if ke = event.as_a?(Godot::InputEventKey)
      return false if ke.is_echo
      if ke.get_physical_keycode.value == fallback_keycode
        return ke.is_pressed == pressed
      end
    end
    false
  end

  private def cancel_all_active_actions! : Void
    if @left_slot.is_using
      @left_slot.is_using = false
      @left_slot.orb.try(&.set_shake_held(false, manage_mouse_capture: false))
    end
    if @right_slot.is_using
      @right_slot.is_using = false
      @right_slot.orb.try(&.set_shake_held(false, manage_mouse_capture: false))
    end
    cancel_throw_charge!(Alchemy::HandSide::Left) if @left_slot.is_charging_throw
    cancel_throw_charge!(Alchemy::HandSide::Right) if @right_slot.is_charging_throw
    sync_player_mouse_look_suppression!
  end

  private def sync_player_mouse_look_suppression! : Void
    if player = find_succ_player
      player.mouse_look_suppressed = any_hand_using?
    end
  end

  private def current_viewport_size : Vector2
    if !@pointer.null? && alive? && is_inside_tree
      if vp = get_viewport
        vr = vp.get_visible_rect
        if vr.size.x > 1.0_f32 && vr.size.y > 1.0_f32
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

  private def build_hud_overlay! : Void
    return if @pointer.null? || !alive?

    # Center crosshair dot + context pickup prompt
    reticle = Godot.create(Godot::ColorRect)
    reticle.set_name("CenterReticle")
    reticle.set_mouse_filter(Godot::Control::MouseFilter::MouseFilterIgnore)
    reticle.set_color(Color.new(1.0_f32, 1.0_f32, 1.0_f32, 0.72_f32))
    reticle.set_anchors_preset(Godot::Control::LayoutPreset::PresetCenter)
    reticle.set_offset(0_i64, -2.0_f64)
    reticle.set_offset(1_i64, -2.0_f64)
    reticle.set_offset(2_i64, 2.0_f64)
    reticle.set_offset(3_i64, 2.0_f64)
    add_child(reticle)

    prompt = Godot.create(Godot::Label)
    prompt.set_name("AimPromptLabel")
    prompt.set_mouse_filter(Godot::Control::MouseFilter::MouseFilterIgnore)
    prompt.set_anchors_preset(Godot::Control::LayoutPreset::PresetCenter)
    prompt.set_offset(0_i64, -220.0_f64)
    prompt.set_offset(1_i64, 18.0_f64)
    prompt.set_offset(2_i64, 220.0_f64)
    prompt.set_offset(3_i64, 48.0_f64)
    prompt.call("set_horizontal_alignment", 1_i64)
    add_child(prompt)
    @aim_prompt_label = prompt

    orb_lbl = Godot.create(Godot::Label)
    orb_lbl.set_name("OrbStatusLabel")
    orb_lbl.set_mouse_filter(Godot::Control::MouseFilter::MouseFilterIgnore)
    orb_lbl.set_anchors_preset(Godot::Control::LayoutPreset::PresetCenterBottom)
    orb_lbl.set_offset(0_i64, -260.0_f64)
    orb_lbl.set_offset(1_i64, -44.0_f64)
    orb_lbl.set_offset(2_i64, 260.0_f64)
    orb_lbl.set_offset(3_i64, -14.0_f64)
    orb_lbl.call("set_horizontal_alignment", 1_i64)
    add_child(orb_lbl)
    @orb_status_label = orb_lbl

    @left_card_root, @left_card_tex, @left_card_label, @left_charge_bg, @left_charge_fill = create_hand_widgets!("LeftHand")
    @right_card_root, @right_card_tex, @right_card_label, @right_charge_bg, @right_charge_fill = create_hand_widgets!("RightHand")

    update_hand_card_visual!(Alchemy::HandSide::Left)
    update_hand_card_visual!(Alchemy::HandSide::Right)
  end

  private def create_hand_widgets!(prefix : String) : Tuple(Godot::Control, Godot::TextureRect, Godot::Label, Godot::ColorRect, Godot::ColorRect)
    card = Godot.create(Godot::Control)
    card.set_name("#{prefix}Card")
    card.set_mouse_filter(Godot::Control::MouseFilter::MouseFilterIgnore)
    card.set_size(Vector2.new(Alchemy::HandSlot::CARD_WIDTH, Alchemy::HandSlot::CARD_HEIGHT))
    card.set_pivot_offset(Vector2.new(Alchemy::HandSlot::CARD_WIDTH * 0.5_f32, Alchemy::HandSlot::CARD_HEIGHT * 0.5_f32))
    card.set_visible(false)
    add_child(card)

    tex_rect = Godot.create(Godot::TextureRect)
    tex_rect.set_name("Icon")
    tex_rect.set_mouse_filter(Godot::Control::MouseFilter::MouseFilterIgnore)
    tex_rect.set_position(Vector2.new(14.0_f32, 4.0_f32))
    tex_rect.set_size(Vector2.new(120.0_f32, 120.0_f32))
    tex_rect.call("set_expand_mode", 1_i64)  # EXPAND_IGNORE_SIZE
    tex_rect.call("set_stretch_mode", 5_i64) # STRETCH_KEEP_ASPECT_CENTERED
    tex_rect.call("set_texture_filter", 1_i64)
    card.add_child(tex_rect)

    lbl = Godot.create(Godot::Label)
    lbl.set_name("NameLabel")
    lbl.set_mouse_filter(Godot::Control::MouseFilter::MouseFilterIgnore)
    lbl.set_position(Vector2.new(-16.0_f32, 124.0_f32))
    lbl.set_size(Vector2.new(180.0_f32, 24.0_f32))
    lbl.call("set_horizontal_alignment", 1_i64)
    card.add_child(lbl)

    charge_bg = Godot.create(Godot::ColorRect)
    charge_bg.set_name("#{prefix}ChargeBg")
    charge_bg.set_mouse_filter(Godot::Control::MouseFilter::MouseFilterIgnore)
    charge_bg.set_color(Color.new(0.08_f32, 0.10_f32, 0.14_f32, 0.80_f32))
    charge_bg.set_size(Vector2.new(140.0_f32, 10.0_f32))
    charge_bg.set_visible(false)
    add_child(charge_bg)

    charge_fill = Godot.create(Godot::ColorRect)
    charge_fill.set_name("Fill")
    charge_fill.set_mouse_filter(Godot::Control::MouseFilter::MouseFilterIgnore)
    charge_fill.set_color(Color.new(0.98_f32, 0.76_f32, 0.22_f32, 0.95_f32))
    charge_fill.set_position(Vector2.new(2.0_f32, 2.0_f32))
    charge_fill.set_size(Vector2.new(0.0_f32, 6.0_f32))
    charge_bg.add_child(charge_fill)

    {card, tex_rect, lbl, charge_bg, charge_fill}
  end

  private def update_hand_card_visual!(side : Alchemy::HandSide) : Void
    return if @pointer.null? || !alive?
    slot = slot_for(side)
    card = side == Alchemy::HandSide::Left ? @left_card_root : @right_card_root
    tex_rect = side == Alchemy::HandSide::Left ? @left_card_tex : @right_card_tex
    lbl = side == Alchemy::HandSide::Left ? @left_card_label : @right_card_label
    return unless card && tex_rect && lbl

    if slot.holds_ingredient? && (spec = slot.ingredient)
      card.set_visible(true)
      tex = IngredientList.load_master.find(spec.id).try(&.effective_texture) ||
            Alchemy::PlaceholderTextures.for_color(spec.id, spec.color, 32)
      tex_rect.set_texture(tex) if tex
      use_key = side == Alchemy::HandSide::Left ? "Q" : "E"
      lbl.set_text("#{spec.display_name} [#{use_key}]")
      update_hand_card_transform!(side, 0.0_f32)
    else
      card.set_visible(false)
    end
  end

  private def update_hand_card_transform!(side : Alchemy::HandSide, charge_ratio : Float32) : Void
    return if @pointer.null? || !alive?
    slot = slot_for(side)
    vp_sz = current_viewport_size
    base = slot.resting_card_position(vp_sz)
    wind_off, wind_rot = compute_windup_pose(side, charge_ratio, slot.windup_phase)

    if card = (side == Alchemy::HandSide::Left ? @left_card_root : @right_card_root)
      if slot.holds_ingredient?
        card.set_position(Vector2.new(base.x + slot.drag_offset.x + wind_off.x, base.y + slot.drag_offset.y + wind_off.y))
        card.set_rotation(wind_rot.to_f64)
      end
    end

    c_bg = side == Alchemy::HandSide::Left ? @left_charge_bg : @right_charge_bg
    c_fill = side == Alchemy::HandSide::Left ? @left_charge_fill : @right_charge_fill
    if c_bg && c_fill
      if slot.is_charging_throw && charge_ratio > 0.01_f32
        c_bg.set_visible(true)
        bar_x = side == Alchemy::HandSide::Left ? 98.0_f32 : (vp_sz.x - 98.0_f32 - 140.0_f32)
        c_bg.set_position(Vector2.new(bar_x, vp_sz.y - 36.0_f32))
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

  private def update_hud_prompts! : Void
    if lbl = @aim_prompt_label
      prompt_str = ""
      if player = find_succ_player
        if item = resolve_world_item(player.get_interact_collider)
          hints = [] of String
          hints << "LMB: Left Hand" if @left_slot.empty?
          hints << "RMB: Right Hand" if @right_slot.empty?
          hint_prefix = hints.empty? ? "(Hands Full)" : "[#{hints.join(" | ")}]"
          if item.godot_as?(WorldPotionOrb)
            prompt_str = "#{hint_prefix} Potion Orb"
          elsif w_ing = item.godot_as?(WorldIngredient)
            prompt_str = "#{hint_prefix} #{w_ing.resolved_spec.display_name}"
          end
        end
      end
      lbl.set_text(prompt_str)
    end

    if status_lbl = @orb_status_label
      active_orb : PotionOrb? = @left_slot.orb || @right_slot.orb
      if orb = active_orb
        side_is_left = (@left_slot.orb == orb)
        use_k = side_is_left ? "Q" : "E"
        dump_k = side_is_left ? "TAB" : "R"
        ing_list = IngredientList.load_master

        cur_name = if cid = orb.current_substance_id
                     ing_list.find_spec(cid).try(&.display_name) || cid
                   else
                     "Empty"
                   end

        if !orb.pending_ingredients.empty?
          pend_names = orb.pending_ingredients.map { |pid| ing_list.find_spec(pid).try(&.display_name) || pid }.join(" + ")
          base_prefix = orb.current_substance_id ? "#{cur_name} + " : ""
          status_lbl.set_text("Orb: #{base_prefix}#{pend_names}  —  Hold [#{use_k}] & Shake to Mix  |  [#{dump_k}] Discard")
        elsif orb.current_substance_id
          opp_slot = side_is_left ? @right_slot : @left_slot
          opp_label = side_is_left ? "Right Hand" : "Left Hand"
          dump_action = opp_slot.empty? ? "Pour into #{opp_label}" : "Dump at Feet"
          status_lbl.set_text("Orb: #{cur_name}  |  [#{dump_k}] #{dump_action}")
        else
          status_lbl.set_text("Orb: Empty")
        end
      else
        status_lbl.set_text("")
      end
    end
  end
end
