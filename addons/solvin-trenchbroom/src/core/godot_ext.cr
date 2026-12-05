# Core Godot & Diorite engine extensions supporting off-tree spatial transforms,
# raw pointer metadata, Euler basis math, and frame-safe debug draw queues.

module Diorite
  class DebugDrawManager
    @@active_count : Int32 = 0
    @@active_instances = [] of DebugDrawManager
    @@shutdown_hooked : Bool = false

    protected def self.ensure_shutdown_hook! : Void
      return if @@shutdown_hooked
      @@shutdown_hooked = true
      Godot::Bridge.register_shutdown_callback do
        @@active_instances.clear
        @@active_count = 0
      end
    end

    def self.active_count : Int32
      @@active_instances.reject! { |m| !m.alive? || !m.is_inside_tree }
      @@active_count = @@active_instances.size
    end

    def self.active_count=(val : Int32)
      @@active_count = val
    end

    def _ready : Void
      ensure_class_shutdown!
      previous_def
      if alive?
        @@active_instances.reject! { |m| !m.alive? || !m.is_inside_tree }
        @@active_instances << self unless @@active_instances.any? { |m| m.pointer == self.pointer }
        @@active_count = @@active_instances.size
      end
    end

    def _process(delta : Float64) : Void
      ensure_class_shutdown!
      if alive? && !@@active_instances.any? { |m| m.pointer == self.pointer }
        @@active_instances << self
      end
      @@active_instances.reject! { |m| !m.alive? || !m.is_inside_tree }
      @@active_count = @@active_instances.size
      previous_def(delta)
    end

    private def ensure_class_shutdown! : Void
      DebugDrawManager.ensure_shutdown_hook!
    end
  end

  class CommandQueue
    @last_push_frame : UInt64 = 0_u64

    # Prevents unbounded queue growth when `DebugDraw` commands are pushed in a scene without an active `DebugDrawManager`.
    private def auto_clean_stale_frame! : Void
      return if @frozen
      cur_frame = Godot::Engine.instance.get_process_frames.to_u64! rescue 0_u64
      if cur_frame != 0_u64 && @last_push_frame != 0_u64 && cur_frame != @last_push_frame
        @commands_3d.reject! { |c| c.duration <= 0.0 }
        @commands_2d.reject! { |c| c.duration <= 0.0 }
        @text_3d.reject! { |c| c.duration <= 0.0 }
        @text_2d.reject! { |c| c.duration <= 0.0 }
      elsif @commands_3d.size > 2048
        @commands_3d.reject! { |c| c.duration <= 0.0 }
      end
      @last_push_frame = cur_frame if cur_frame != 0_u64
    end

    def push_3d(cmd : Command3D) : Void
      auto_clean_stale_frame!
      previous_def(cmd)
    end

    def push_2d(cmd : Command2D) : Void
      auto_clean_stale_frame!
      previous_def(cmd)
    end

    def push_text_3d(cmd : TextCommand3D) : Void
      auto_clean_stale_frame!
      previous_def(cmd)
    end

    def push_text_2d(cmd : TextCommand2D) : Void
      auto_clean_stale_frame!
      previous_def(cmd)
    end
  end
end

module Godot
  struct Basis
    def self.from_euler(euler : Vector3) : Basis
      c_x = Math.cos(euler.x.to_f32)
      s_x = Math.sin(euler.x.to_f32)
      c_y = Math.cos(euler.y.to_f32)
      s_y = Math.sin(euler.y.to_f32)
      c_z = Math.cos(euler.z.to_f32)
      s_z = Math.sin(euler.z.to_f32)

      Basis.new(
        Vector3.new(c_y * c_z + s_y * s_x * s_z, -c_y * s_z + s_y * s_x * c_z, s_y * c_x),
        Vector3.new(c_x * s_z, c_x * c_z, -s_x),
        Vector3.new(-s_y * c_z + c_y * s_x * s_z, s_y * s_z + c_y * s_x * c_z, c_y * c_x)
      )
    end

    def get_euler : Vector3
      m12 = @y.z
      if m12 < 0.999999_f32
        if m12 > -0.999999_f32
          Vector3.new(
            Math.asin(-m12.clamp(-1.0_f32, 1.0_f32)).to_f32,
            Math.atan2(@x.z, @z.z).to_f32,
            Math.atan2(@y.x, @y.y).to_f32
          )
        else
          Vector3.new((Math::PI * 0.5).to_f32, Math.atan2(@x.y, @x.x).to_f32, 0.0_f32)
        end
      else
        Vector3.new((-Math::PI * 0.5).to_f32, -Math.atan2(@x.y, @x.x).to_f32, 0.0_f32)
      end
    end
  end

  class Object
    def set_meta(name : String, value : Pointer(Void)) : Void
      return if @pointer.null? || !Bridge.init_done?
      check_alive!
      if value.null?
        remove_meta(name)
        return
      end
      godot_bind(@@mb_set_meta, "Object", "set_meta", 3776071444_i64)
      sn_0 = Bridge.make_string_name(name)
      arg_0 = sn_0
      val_1 = value
      var_1 = StaticArray(UInt8, 24).new(0_u8)
      Bridge.variant_from_type(24, var_1.to_unsafe.as(Void*), pointerof(val_1).as(Void*))
      arg_1 = var_1.to_unsafe.as(Void*)
      args = StaticArray[arg_0, arg_1]
      godot_ptrcall_void(@@mb_set_meta, @pointer, args.to_unsafe.as(Void**))
    ensure
      Bridge.free_string_name(sn_0) if sn_0
    end

    def get_meta(name : String, default : Pointer(Void)? = nil) : Pointer(Void)
      fallback = default || Pointer(Void).null
      return fallback if @pointer.null? || !Bridge.init_done?
      check_alive!
      return fallback unless has_meta(name)
      godot_bind(@@mb_get_meta, "Object", "get_meta", 3990617847_i64)
      sn_0 = Bridge.make_string_name(name)
      arg_0 = sn_0
      def_var = StaticArray(UInt8, 24).new(0_u8)
      arg_1 = def_var.to_unsafe.as(Void*)
      args = StaticArray[arg_0, arg_1]
      ret_var = StaticArray(UInt8, 24).new(0_u8)
      has_ret_var = false
      godot_ptrcall(@@mb_get_meta, @pointer, args.to_unsafe.as(Void**), ret_var.to_unsafe.as(Void*))
      has_ret_var = true
      ret_ptr = Pointer(Void).null
      Bridge.type_from_variant(24, pointerof(ret_ptr).as(Void*), ret_var.to_unsafe.as(Void*))
      return ret_ptr unless ret_ptr.null?
      addr = 0_i64
      Bridge.type_from_variant(2, pointerof(addr).as(Void*), ret_var.to_unsafe.as(Void*))
      addr != 0_i64 ? Pointer(Void).new(addr.to_u64) : fallback
    ensure
      Bridge.variant_destroy(ret_var.to_unsafe.as(Void*)) if has_ret_var && pointerof(ret_var)
      Bridge.free_string_name(sn_0) if sn_0
    end
  end

  class Node3D < Node
    def global_transform : Transform3D
      return @global_transform if @pointer.null?
      return get_global_transform if is_inside_tree
      xf = get_transform
      unless is_set_as_top_level
        p = get_parent
        while p && !p.pointer.null?
          if p3d = p.godot_as?(Node3D)
            xf = p3d.get_transform * xf
            break if p3d.is_set_as_top_level
          end
          p = p.get_parent
        end
      end
      xf
    end

    def global_transform=(v : Transform3D)
      @global_transform = v
      return if @pointer.null?
      if is_inside_tree
        set_global_transform(v)
      elsif !is_set_as_top_level && (p = get_parent) && !p.pointer.null? && (p3d = p.godot_as?(Node3D))
        set_transform(p3d.global_transform.affine_inverse * v)
      else
        set_transform(v)
      end
    end

    def global_position : Vector3
      return @global_position if @pointer.null?
      is_inside_tree ? get_global_position : global_transform.origin
    end

    def global_position=(v : Vector3)
      @global_position = v
      @has_explicit_global_pos = true
      return if @pointer.null?
      if is_inside_tree
        set_global_position(v)
      elsif !is_set_as_top_level && (p = get_parent) && !p.pointer.null? && (p3d = p.godot_as?(Node3D))
        set_position(p3d.global_transform.affine_inverse * v)
      else
        set_position(v)
      end
    end

    def global_basis : Basis
      return @global_basis if @pointer.null?
      is_inside_tree ? get_global_basis : global_transform.basis
    end

    def global_basis=(v : Basis)
      @global_basis = v
      return if @pointer.null?
      if is_inside_tree
        set_global_basis(v)
      elsif !is_set_as_top_level && (p = get_parent) && !p.pointer.null? && (p3d = p.godot_as?(Node3D))
        set_basis(p3d.global_basis.inverse * v)
      else
        set_basis(v)
      end
    end
  end

  class PhysicsBody3D < CollisionObject3D
    def test_move(from : Transform3D, motion : Vector3, collision : KinematicCollision3D? = nil, safe_margin : Float64 = 0.001_f64, recovery_as_collision : Bool = false, max_collisions : Int64 = 1_i64) : Bool
      return false if @pointer.null? || !is_inside_tree
      if col = collision
        if !col.pointer.null? && col.alive?
          col.ensure_ref_initialized!
        end
      end
      godot_bind(@@mb_test_move, "PhysicsBody3D", "test_move", 2481691619_i64)
      val_0 = from
      arg_0 = pointerof(val_0).as(Void*)
      val_1 = motion
      arg_1 = pointerof(val_1).as(Void*)
      arg_ptr_2 = collision ? collision.pointer : Pointer(Void).null
      arg_2 = pointerof(arg_ptr_2).as(Void*)
      val_3 = safe_margin.to_f64
      arg_3 = pointerof(val_3).as(Void*)
      val_4 = recovery_as_collision
      arg_4 = pointerof(val_4).as(Void*)
      val_5 = max_collisions.to_i64
      arg_5 = pointerof(val_5).as(Void*)
      args = StaticArray[arg_0, arg_1, arg_2, arg_3, arg_4, arg_5]
      godot_ptrcall_bool(@@mb_test_move, @pointer, args.to_unsafe.as(Void**))
    end
  end
end
