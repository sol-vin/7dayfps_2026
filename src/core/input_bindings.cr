# Centralized keyboard, mouse, and Xbox / XInput controller binding registry, custom rebinding store,
# trigger hysteresis edge-detectors, and analog stick helpers for 7dayfps_2026.
module InputBindings
  extend self

  ALL_DEVICES        = -1_i64
  MAX_JOYPAD_DEVICES =  4_i64

  DEFAULT_STICK_DEADZONE    = 0.16_f32
  DEFAULT_LOOK_EXPONENT     = 1.65_f32
  DEFAULT_CURSOR_EXPONENT   = 1.45_f32
  TRIGGER_PRESS_THRESHOLD   = 0.55_f32
  TRIGGER_RELEASE_THRESHOLD = 0.30_f32

  enum BindingKind
    KEY
    MOUSE_BUTTON
    JOY_BUTTON
    JOY_AXIS
  end

  struct BindingSpec
    getter kind : BindingKind
    getter code : Int64
    getter axis_sign : Float32

    def initialize(@kind : BindingKind, @code : Int64, axis_sign : Float32 = 1.0_f32)
      @axis_sign = axis_sign < 0.0_f32 ? -1.0_f32 : 1.0_f32
    end

    def self.key(k : Godot::Key) : BindingSpec
      new(BindingKind::KEY, k.value)
    end

    def self.mouse_button(b : Godot::MouseButton) : BindingSpec
      new(BindingKind::MOUSE_BUTTON, b.value)
    end

    def self.joy_button(b : Godot::JoyButton) : BindingSpec
      new(BindingKind::JOY_BUTTON, b.value)
    end

    def self.joy_axis(a : Godot::JoyAxis, sign : Float32 = 1.0_f32) : BindingSpec
      new(BindingKind::JOY_AXIS, a.value, sign)
    end

    def to_token : String
      case @kind
      when BindingKind::KEY
        "key:#{@code}"
      when BindingKind::MOUSE_BUTTON
        "mouse:#{@code}"
      when BindingKind::JOY_BUTTON
        "joy_btn:#{@code}"
      when BindingKind::JOY_AXIS
        "joy_axis:#{@code}:#{@axis_sign < 0.0_f32 ? -1 : 1}"
      else
        "key:#{@code}"
      end
    end

    def self.parse(raw : String) : BindingSpec?
      parts = raw.strip.split(':')
      return nil if parts.size < 2
      prefix = parts[0].strip.downcase
      code_val = parts[1].strip.to_i64?
      return nil unless code_val

      case prefix
      when "key"
        return nil if code_val <= 0_i64
        new(BindingKind::KEY, code_val)
      when "mouse"
        return nil if code_val <= 0_i64
        new(BindingKind::MOUSE_BUTTON, code_val)
      when "joy_btn"
        return nil if code_val < 0_i64
        new(BindingKind::JOY_BUTTON, code_val)
      when "joy_axis"
        return nil if code_val < 0_i64
        sign_f = 1.0_f32
        if parts.size >= 3
          if sv = parts[2].strip.to_f32?
            sign_f = sv < 0.0_f32 ? -1.0_f32 : 1.0_f32
          end
        end
        new(BindingKind::JOY_AXIS, code_val, sign_f)
      else
        nil
      end
    end

    def display_label : String
      case @kind
      when BindingKind::KEY
        InputBindings.format_key_code(@code)
      when BindingKind::MOUSE_BUTTON
        InputBindings.format_mouse_button_code(@code)
      when BindingKind::JOY_BUTTON
        InputBindings.format_joy_button_code(@code)
      when BindingKind::JOY_AXIS
        InputBindings.format_joy_axis_code(@code, @axis_sign)
      else
        "Unbound"
      end
    end
  end

  struct RebindableAction
    getter id : String
    getter label : String
    getter kbm_action : String
    getter controller_action : String
    getter default_kbm : BindingSpec
    getter default_controller : BindingSpec
    getter deadzone : Float64

    def initialize(
      @id : String,
      @label : String,
      @kbm_action : String,
      @controller_action : String,
      @default_kbm : BindingSpec,
      @default_controller : BindingSpec,
      @deadzone : Float64 = 0.20_f64,
    )
    end
  end

  REBINDABLE_ACTIONS = [
    RebindableAction.new(
      "forward",
      "Move Forward",
      "forward",
      "forward",
      BindingSpec.key(Godot::Key::W),
      BindingSpec.joy_axis(Godot::JoyAxis::LeftY, -1.0_f32),
      0.2_f64
    ),
    RebindableAction.new(
      "back",
      "Move Backward",
      "back",
      "back",
      BindingSpec.key(Godot::Key::S),
      BindingSpec.joy_axis(Godot::JoyAxis::LeftY, 1.0_f32),
      0.2_f64
    ),
    RebindableAction.new(
      "left",
      "Move Left",
      "left",
      "left",
      BindingSpec.key(Godot::Key::A),
      BindingSpec.joy_axis(Godot::JoyAxis::LeftX, -1.0_f32),
      0.2_f64
    ),
    RebindableAction.new(
      "right",
      "Move Right",
      "right",
      "right",
      BindingSpec.key(Godot::Key::D),
      BindingSpec.joy_axis(Godot::JoyAxis::LeftX, 1.0_f32),
      0.2_f64
    ),
    RebindableAction.new(
      "jump",
      "Jump",
      "jump",
      "jump",
      BindingSpec.key(Godot::Key::Space),
      BindingSpec.joy_button(Godot::JoyButton::A),
      0.2_f64
    ),
    RebindableAction.new(
      "crouch",
      "Crouch",
      "crouch",
      "crouch",
      BindingSpec.key(Godot::Key::Ctrl),
      BindingSpec.joy_button(Godot::JoyButton::B),
      0.2_f64
    ),
    RebindableAction.new(
      "sprint",
      "Sprint",
      "sprint",
      "sprint",
      BindingSpec.key(Godot::Key::Shift),
      BindingSpec.joy_button(Godot::JoyButton::LeftStick),
      0.2_f64
    ),
    RebindableAction.new(
      "hand_left",
      "Left Hand (Pick Up / Throw)",
      "hand_left",
      "hand_left",
      BindingSpec.mouse_button(Godot::MouseButton::Left),
      BindingSpec.joy_axis(Godot::JoyAxis::TriggerLeft, 1.0_f32),
      0.2_f64
    ),
    RebindableAction.new(
      "hand_right",
      "Right Hand (Pick Up / Throw)",
      "hand_right",
      "hand_right",
      BindingSpec.mouse_button(Godot::MouseButton::Right),
      BindingSpec.joy_axis(Godot::JoyAxis::TriggerRight, 1.0_f32),
      0.2_f64
    ),
    RebindableAction.new(
      "use_left",
      "Use / Shake Left Hand",
      "use_left",
      "use_left",
      BindingSpec.key(Godot::Key::Q),
      BindingSpec.joy_button(Godot::JoyButton::LeftShoulder),
      0.2_f64
    ),
    RebindableAction.new(
      "use_right",
      "Use / Shake Right Hand",
      "use_right",
      "use_right",
      BindingSpec.key(Godot::Key::E),
      BindingSpec.joy_button(Godot::JoyButton::RightShoulder),
      0.2_f64
    ),
    RebindableAction.new(
      "use_secondary_left",
      "Dump / Turn Page (Left)",
      "use_secondary_left",
      "use_secondary_left",
      BindingSpec.key(Godot::Key::Tab),
      BindingSpec.joy_button(Godot::JoyButton::DpadLeft),
      0.2_f64
    ),
    RebindableAction.new(
      "use_secondary_right",
      "Dump / Turn Page (Right)",
      "use_secondary_right",
      "use_secondary_right",
      BindingSpec.key(Godot::Key::R),
      BindingSpec.joy_button(Godot::JoyButton::Y),
      0.2_f64
    ),
    RebindableAction.new(
      "interact",
      "World Interact",
      "interact",
      "interact",
      BindingSpec.key(Godot::Key::F),
      BindingSpec.joy_button(Godot::JoyButton::X),
      0.25_f64
    ),
  ]

  @@custom_kbm = Hash(String, BindingSpec).new
  @@custom_controller = Hash(String, BindingSpec).new

  # Hysteresis trigger latches so `InputEventJoypadMotion` fires discrete press/release edges cleanly.
  @@axis_latches = Hash(String, Bool).new

  def reset_trigger_latches! : Void
    @@axis_latches.clear
  end

  def consume_action_edge?(event : Godot::InputEvent, action_name : String, pressed : Bool) : Bool
    return false unless pin_event!(event)
    return false unless Godot::Bridge.init_done? && Godot::InputMap.has_action?(action_name)

    if jm = event.as_a?(Godot::InputEventJoypadMotion)
      axis_key = "#{action_name}:#{jm.get_axis.value}"
      mag = jm.get_axis_value.to_f32.abs
      was_latched = @@axis_latches[axis_key]? || false
      if pressed
        if !was_latched && mag >= TRIGGER_PRESS_THRESHOLD && event.is_action_pressed(action_name, false, false)
          @@axis_latches[axis_key] = true
          return true
        end
      else
        if was_latched && mag <= TRIGGER_RELEASE_THRESHOLD
          @@axis_latches[axis_key] = false
          return true
        end
      end
      return false
    end

    if pressed
      event.is_action_pressed(action_name, false, false)
    else
      event.is_action_released(action_name, false)
    end
  end

  def find_rebindable(id : String) : RebindableAction?
    norm = id.strip.downcase
    REBINDABLE_ACTIONS.find { |a| a.id == norm }
  end

  def custom_kbm?(id : String) : Bool
    @@custom_kbm.has_key?(id.strip.downcase)
  end

  def custom_controller?(id : String) : Bool
    @@custom_controller.has_key?(id.strip.downcase)
  end

  def custom_kbm_bindings : Hash(String, BindingSpec)
    @@custom_kbm
  end

  def custom_controller_bindings : Hash(String, BindingSpec)
    @@custom_controller
  end

  def kbm_binding_for(id : String) : BindingSpec
    norm = id.strip.downcase
    if custom = @@custom_kbm[norm]?
      return custom
    end
    if act = find_rebindable(norm)
      return act.default_kbm
    end
    BindingSpec.key(Godot::Key::F)
  end

  def controller_binding_for(id : String) : BindingSpec
    norm = id.strip.downcase
    if custom = @@custom_controller[norm]?
      return custom
    end
    if act = find_rebindable(norm)
      return act.default_controller
    end
    BindingSpec.joy_button(Godot::JoyButton::A)
  end

  def kbm_display_for(id : String) : String
    norm = id.strip.downcase
    spec = kbm_binding_for(norm)
    if norm == "crouch" && !custom_kbm?(norm)
      return "Ctrl / C"
    end
    spec.display_label
  end

  def controller_display_for(id : String) : String
    controller_binding_for(id.strip.downcase).display_label
  end

  def set_kbm_binding!(id : String, spec : BindingSpec, apply : Bool = true) : Bool
    act = find_rebindable(id)
    return false unless act
    return false unless spec.kind == BindingKind::KEY || spec.kind == BindingKind::MOUSE_BUTTON
    if spec == act.default_kbm
      @@custom_kbm.delete(act.id)
    else
      @@custom_kbm[act.id] = spec
    end
    apply_bindings_to_input_map! if apply
    true
  end

  def set_controller_binding!(id : String, spec : BindingSpec, apply : Bool = true) : Bool
    act = find_rebindable(id)
    return false unless act
    return false unless spec.kind == BindingKind::JOY_BUTTON || spec.kind == BindingKind::JOY_AXIS
    if spec == act.default_controller
      @@custom_controller.delete(act.id)
    else
      @@custom_controller[act.id] = spec
    end
    apply_bindings_to_input_map! if apply
    true
  end

  def reset_default_bindings!(apply : Bool = true) : Void
    @@custom_kbm.clear
    @@custom_controller.clear
    reset_trigger_latches!
    apply_bindings_to_input_map! if apply
  end

  # Captures a valid Keyboard or Mouse Button binding from `event` during interactive UI rebinding.
  # Ignores `Escape` (reserved for cancel), echo repeats, releases, and mouse scroll wheel ticks.
  def capture_kbm_binding(event : Godot::InputEvent) : BindingSpec?
    return nil unless pin_event!(event)
    if ke = event.as_a?(Godot::InputEventKey)
      return nil if !ke.is_pressed || ke.is_echo
      pkc = ke.get_physical_keycode
      kc = ke.get_keycode
      chosen = (pkc != Godot::Key::None) ? pkc : kc
      return nil if chosen == Godot::Key::None || chosen == Godot::Key::Escape
      return BindingSpec.key(chosen)
    elsif mb = event.as_a?(Godot::InputEventMouseButton)
      return nil unless mb.is_pressed
      btn = mb.get_button_index
      case btn
      when Godot::MouseButton::Left,
           Godot::MouseButton::Right,
           Godot::MouseButton::Middle,
           Godot::MouseButton::Xbutton1,
           Godot::MouseButton::Xbutton2
        return BindingSpec.mouse_button(btn)
      else
        return nil
      end
    end
    nil
  end

  # Captures a valid Controller button or trigger/stick axis from `event` during interactive UI rebinding.
  # Ignores `JoyButton::Start` (`Menu`, reserved for cancel).
  def capture_controller_binding(event : Godot::InputEvent) : BindingSpec?
    return nil unless pin_event!(event)
    if jb = event.as_a?(Godot::InputEventJoypadButton)
      return nil unless jb.is_pressed
      btn = jb.get_button_index
      return nil if btn == Godot::JoyButton::Start
      return BindingSpec.joy_button(btn)
    elsif jm = event.as_a?(Godot::InputEventJoypadMotion)
      axis = jm.get_axis
      val = jm.get_axis_value.to_f32
      if axis == Godot::JoyAxis::TriggerLeft || axis == Godot::JoyAxis::TriggerRight
        return val >= 0.60_f32 ? BindingSpec.joy_axis(axis, 1.0_f32) : nil
      else
        return val.abs >= 0.70_f32 ? BindingSpec.joy_axis(axis, val < 0.0_f32 ? -1.0_f32 : 1.0_f32) : nil
      end
    end
    nil
  end

  def pin_event!(event : Godot::InputEvent) : Bool
    !event.pointer.null? && event.alive?
  end

  def is_joypad_button_press?(event : Godot::InputEvent, button : Godot::JoyButton) : Bool
    return false unless pin_event!(event)
    if jb = event.as_a?(Godot::InputEventJoypadButton)
      return jb.is_pressed && jb.get_button_index == button
    end
    false
  end

  def is_joypad_event?(event : Godot::InputEvent) : Bool
    return false unless pin_event!(event)
    return true if event.as_a?(Godot::InputEventJoypadButton)
    if jm = event.as_a?(Godot::InputEventJoypadMotion)
      return jm.get_axis_value.abs >= 0.25
    end
    false
  end

  def ensure_registered! : Void
    apply_bindings_to_input_map!
  end

  def apply_bindings_to_input_map! : Void
    return unless Godot::Bridge.init_done?

    REBINDABLE_ACTIONS.each do |act|
      ensure_action!(act.kbm_action, act.deadzone)
      ensure_action!(act.controller_action, act.deadzone) if act.controller_action != act.kbm_action
    end

    REBINDABLE_ACTIONS.map(&.kbm_action).concat(REBINDABLE_ACTIONS.map(&.controller_action)).uniq.each do |map_act|
      Godot::InputMap.action_erase_events(map_act) if Godot::InputMap.has_action?(map_act)
    end

    REBINDABLE_ACTIONS.each do |act|
      kbm_spec = kbm_binding_for(act.id)
      pad_spec = controller_binding_for(act.id)

      add_spec_event!(act.kbm_action, kbm_spec)
      if !custom_kbm?(act.id) && act.id == "crouch"
        ensure_physical_key_event!("crouch", Godot::Key::C)
      end

      add_spec_event!(act.controller_action, pad_spec)
    end

    # Pause / Resume: Escape + Xbox Menu (Start)
    ensure_action!("pause_menu", 0.2_f64)
    ensure_physical_key_event!("pause_menu", Godot::Key::Escape)
    ensure_joy_button_event!("pause_menu", Godot::JoyButton::Start)

    # UI Focus Navigation (D-Pad + Left Stick + Xbox A to activate)
    ensure_action!("ui_up", 0.25_f64)
    ensure_joy_button_event!("ui_up", Godot::JoyButton::DpadUp)
    ensure_joy_axis_event!("ui_up", Godot::JoyAxis::LeftY, -1.0_f64)

    ensure_action!("ui_down", 0.25_f64)
    ensure_joy_button_event!("ui_down", Godot::JoyButton::DpadDown)
    ensure_joy_axis_event!("ui_down", Godot::JoyAxis::LeftY, 1.0_f64)

    ensure_action!("ui_left", 0.25_f64)
    ensure_joy_button_event!("ui_left", Godot::JoyButton::DpadLeft)
    ensure_joy_axis_event!("ui_left", Godot::JoyAxis::LeftX, -1.0_f64)

    ensure_action!("ui_right", 0.25_f64)
    ensure_joy_button_event!("ui_right", Godot::JoyButton::DpadRight)
    ensure_joy_axis_event!("ui_right", Godot::JoyAxis::LeftX, 1.0_f64)

    ensure_action!("ui_accept", 0.2_f64)
    ensure_joy_button_event!("ui_accept", Godot::JoyButton::A)
  end

  def format_key_code(code : Int64) : String
    if k = Godot::Key.from_value?(code)
      case k
      when Godot::Key::Space     then return "Space"
      when Godot::Key::Tab       then return "Tab"
      when Godot::Key::Enter     then return "Enter"
      when Godot::Key::KpEnter   then return "Num Enter"
      when Godot::Key::Backspace then return "Backspace"
      when Godot::Key::Shift     then return "Shift"
      when Godot::Key::Ctrl      then return "Ctrl"
      when Godot::Key::Alt       then return "Alt"
      when Godot::Key::Capslock  then return "Caps Lock"
      when Godot::Key::Up        then return "Up"
      when Godot::Key::Down      then return "Down"
      when Godot::Key::Left      then return "Left"
      when Godot::Key::Right     then return "Right"
      end
      if Godot::Bridge.init_done?
        os_str = (Godot::OS.get_keycode_string(k).to_s rescue "").strip
        return os_str unless os_str.empty?
      end
      if code >= 32_i64 && code <= 126_i64
        return code.to_i32.chr.to_s.upcase
      end
      return k.to_s
    end
    if code >= 32_i64 && code <= 126_i64
      return code.to_i32.chr.to_s.upcase
    end
    "Key #{code}"
  end

  def format_mouse_button_code(code : Int64) : String
    case code
    when 1_i64 then "Left Click"
    when 2_i64 then "Right Click"
    when 3_i64 then "Middle Click"
    when 8_i64 then "Mouse 4"
    when 9_i64 then "Mouse 5"
    else            "Mouse #{code}"
    end
  end

  def format_joy_button_code(code : Int64) : String
    if b = Godot::JoyButton.from_value?(code)
      case b
      when Godot::JoyButton::A             then return "A"
      when Godot::JoyButton::B             then return "B"
      when Godot::JoyButton::X             then return "X"
      when Godot::JoyButton::Y             then return "Y"
      when Godot::JoyButton::Back          then return "View"
      when Godot::JoyButton::Guide         then return "Guide"
      when Godot::JoyButton::Start         then return "Menu"
      when Godot::JoyButton::LeftStick     then return "L3"
      when Godot::JoyButton::RightStick    then return "R3"
      when Godot::JoyButton::LeftShoulder  then return "LB"
      when Godot::JoyButton::RightShoulder then return "RB"
      when Godot::JoyButton::DpadUp        then return "D-Pad Up"
      when Godot::JoyButton::DpadDown      then return "D-Pad Down"
      when Godot::JoyButton::DpadLeft      then return "D-Pad Left"
      when Godot::JoyButton::DpadRight     then return "D-Pad Right"
      end
    end
    "Btn #{code}"
  end

  def format_joy_axis_code(code : Int64, axis_sign : Float32) : String
    if ax = Godot::JoyAxis.from_value?(code)
      case ax
      when Godot::JoyAxis::TriggerLeft  then return "LT"
      when Godot::JoyAxis::TriggerRight then return "RT"
      when Godot::JoyAxis::LeftX        then return axis_sign < 0.0_f32 ? "L-Stick Left" : "L-Stick Right"
      when Godot::JoyAxis::LeftY        then return axis_sign < 0.0_f32 ? "L-Stick Up" : "L-Stick Down"
      when Godot::JoyAxis::RightX       then return axis_sign < 0.0_f32 ? "R-Stick Left" : "R-Stick Right"
      when Godot::JoyAxis::RightY       then return axis_sign < 0.0_f32 ? "R-Stick Up" : "R-Stick Down"
      end
    end
    "Axis #{code}#{axis_sign < 0.0_f32 ? "-" : "+"}"
  end

  private def add_spec_event!(action : String, spec : BindingSpec) : Void
    case spec.kind
    when BindingKind::KEY
      if k = Godot::Key.from_value?(spec.code)
        ensure_physical_key_event!(action, k)
      end
    when BindingKind::MOUSE_BUTTON
      if b = Godot::MouseButton.from_value?(spec.code)
        ensure_mouse_button_event!(action, b)
      end
    when BindingKind::JOY_BUTTON
      if jb = Godot::JoyButton.from_value?(spec.code)
        ensure_joy_button_event!(action, jb)
      end
    when BindingKind::JOY_AXIS
      if ax = Godot::JoyAxis.from_value?(spec.code)
        ensure_joy_axis_event!(action, ax, spec.axis_sign.to_f64)
      end
    end
  end

  private def ensure_action!(name : String, deadzone : Float64) : Void
    if !Godot::InputMap.has_action?(name)
      Godot::InputMap.add_action(name, deadzone)
    end
  end

  private def ensure_physical_key_event!(action : String, key : Godot::Key) : Void
    ev = Godot::InputEventKey.create
    ev.ensure_ref_initialized!
    ev.set_device(ALL_DEVICES)
    ev.set_physical_keycode(key)
    unless Godot::InputMap.action_has_event?(action, ev)
      Godot::InputMap.action_add_event(action, ev)
    end
    ev.unreference
  end

  private def ensure_mouse_button_event!(action : String, button : Godot::MouseButton) : Void
    ev = Godot::InputEventMouseButton.create
    ev.ensure_ref_initialized!
    ev.set_device(ALL_DEVICES)
    ev.set_button_index(button)
    unless Godot::InputMap.action_has_event?(action, ev)
      Godot::InputMap.action_add_event(action, ev)
    end
    ev.unreference
  end

  private def ensure_joy_button_event!(action : String, button : Godot::JoyButton) : Void
    ev = Godot::InputEventJoypadButton.create
    ev.ensure_ref_initialized!
    ev.set_device(ALL_DEVICES)
    ev.set_button_index(button)
    unless Godot::InputMap.action_has_event?(action, ev)
      Godot::InputMap.action_add_event(action, ev)
    end
    ev.unreference
  end

  private def ensure_joy_axis_event!(action : String, axis : Godot::JoyAxis, axis_value : Float64) : Void
    ev = Godot::InputEventJoypadMotion.create
    ev.ensure_ref_initialized!
    ev.set_device(ALL_DEVICES)
    ev.set_axis(axis)
    ev.set_axis_value(axis_value)
    unless Godot::InputMap.action_has_event?(action, ev)
      Godot::InputMap.action_add_event(action, ev)
    end
    ev.unreference
  end
end
