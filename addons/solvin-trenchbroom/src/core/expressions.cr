# Expression handler, global Functions table (`Expressions.procs`), retained scene-tree link cache,
# and support macros (`expr_fn`, `signal_expr`) for TrenchBroom entity events (`on_open`, `on_enter`, `on_press`, etc.).

module Expressions
  extend self

  class Error < Exception
  end

  class SyntaxError < Error
  end

  class UnknownFunctionError < Error
  end

  class MissingNodeError < Error
  end

  class ArgumentError < Error
  end

  struct Arg
    getter raw : String
    getter? quoted : Bool

    def initialize(@raw : String, @quoted : Bool = false)
    end

    def self.from_value(val : Bool | Int32 | Int64 | Float32 | Float64 | String | Godot::Node?) : Arg
      case val
      when Godot::Node
        Arg.new(val.alive? ? val.get_name.to_s : "", false)
      when nil
        Arg.new("", false)
      else
        Arg.new(val.to_s, val.is_a?(String))
      end
    end

    def as_s : String
      @raw
    end

    def as_i! : Int32
      as_i64!.to_i32
    end

    def as_i(fallback : Int32 = 0) : Int32
      as_i64(fallback.to_i64).to_i32
    end

    def as_i64! : Int64
      clean = @raw.strip
      if v = clean.to_i64?
        return v
      elsif fv = clean.to_f64?
        return fv.round.to_i64
      end
      raise ArgumentError.new("Expected integer argument, got '#{@raw}'")
    end

    def as_i64(fallback : Int64 = 0_i64) : Int64
      clean = @raw.strip
      if v = clean.to_i64?
        v
      elsif fv = clean.to_f64?
        fv.round.to_i64
      else
        fallback
      end
    end

    def as_i32! : Int32
      as_i!
    end

    def as_i32(fallback : Int32 = 0) : Int32
      as_i(fallback)
    end

    def as_f! : Float32
      as_f64!.to_f32
    end

    def as_f(fallback : Float32 = 0.0_f32) : Float32
      as_f64(fallback.to_f64).to_f32
    end

    def as_f32! : Float32
      as_f!
    end

    def as_f32(fallback : Float32 = 0.0_f32) : Float32
      as_f(fallback)
    end

    def as_f64! : Float64
      clean = @raw.strip
      if v = clean.to_f64?
        return v
      end
      raise ArgumentError.new("Expected float argument, got '#{@raw}'")
    end

    def as_f64(fallback : Float64 = 0.0) : Float64
      @raw.strip.to_f64? || fallback
    end

    def as_bool! : Bool
      clean = @raw.strip.downcase
      return true if clean == "true" || clean == "1" || clean == "yes" || clean == "on"
      return false if clean == "false" || clean == "0" || clean == "no" || clean == "off"
      raise ArgumentError.new("Expected boolean argument, got '#{@raw}'")
    end

    def as_bool(fallback : Bool = false) : Bool
      clean = @raw.strip.downcase
      return true if clean == "true" || clean == "1" || clean == "yes" || clean == "on"
      return false if clean == "false" || clean == "0" || clean == "no" || clean == "off"
      fallback
    end

    def node(ctx : Context) : Godot::Node
      ctx.node(@raw)
    end

    def node(ctx : Context, type : T.class) : T forall T
      ctx.node(@raw, type)
    end

    def nodes(ctx : Context) : Array(Godot::Node)
      ctx.nodes(@raw)
    end

    def to_s(io : IO) : Void
      io << @raw
    end
  end

  struct Call
    getter name : String
    getter args : Array(Arg)

    def initialize(@name : String, @args : Array(Arg) = [] of Arg)
    end
  end

  class Context
    getter caller : Godot::Node?
    getter actor : Godot::Node3D?
    getter signal_name : String
    getter signal_args : Array(Arg)
    property fn_name : String = ""

    def initialize(
      @caller : Godot::Node? = nil,
      @actor : Godot::Node3D? = nil,
      @signal_name : String = "",
      @signal_args : Array(Arg) = [] of Arg,
      @fn_name : String = ""
    )
    end

    def caller_description : String
      if c = @caller
        return "#{c.get_class}('#{c.get_name}')" if c.alive?
      end
      "<no-caller>"
    end

    def caller! : Godot::Node
      if c = @caller
        return c if c.alive?
      end
      raise ArgumentError.new("Function '#{@fn_name}' requires a valid caller node (invoked in #{@signal_name})")
    end

    def caller_as?(type : T.class) : T? forall T
      if c = @caller
        return Expressions.cast_node?(c, T) if c.alive?
      end
      nil
    end

    def caller_as!(type : T.class) : T forall T
      c = caller!
      if casted = Expressions.cast_node?(c, T)
        return casted
      end
      raise ArgumentError.new("Function '#{@fn_name}' expected caller to be #{T}, got #{c.get_class}('#{c.get_name}')")
    end

    def actor_or_player : Godot::Node3D?
      if a = @actor
        return a if a.alive?
      end
      player
    end

    def actor! : Godot::Node3D
      if a = actor_or_player
        return a if a.alive?
      end
      raise MissingNodeError.new("Function '#{@fn_name}' requires an active actor or player in the scene tree (called on #{caller_description})")
    end

    def actor_as?(type : T.class) : T? forall T
      if a = actor_or_player
        return Expressions.cast_node?(a, T) if a.alive?
      end
      nil
    end

    def actor_as!(type : T.class) : T forall T
      a = actor!
      if casted = Expressions.cast_node?(a, T)
        return casted
      end
      raise ArgumentError.new("Function '#{@fn_name}' expected actor to be #{T}, got #{a.get_class}('#{a.get_name}')")
    end

    def player : Godot::Node3D?
      if a = @actor
        if a.alive? && SolvinTrenchbroom::Hooks.is_player_node?(a)
          return a
        end
      end
      Expressions.find_and_retain_player(@caller || @actor)
    end

    def player! : Godot::Node3D
      if p = player
        return p if p.alive?
      end
      raise MissingNodeError.new("Player node is not loaded in the scene tree (required by '#{@fn_name}' on #{caller_description})")
    end

    def player_as?(type : T.class) : T? forall T
      if a = @actor
        if a.alive?
          if casted = Expressions.cast_node?(a, T)
            return casted
          end
        end
      end
      if p = Expressions.find_and_retain_player(@caller || @actor)
        return Expressions.cast_node?(p, T) if p.alive?
      end
      nil
    end

    def player_as!(type : T.class) : T forall T
      if casted = player_as?(T)
        return casted
      end
      raise MissingNodeError.new("#{T} player is not loaded in the scene tree (required by '#{@fn_name}' on #{caller_description})")
    end

    def node(name_or_path : String) : Godot::Node
      Expressions.resolve_node!(name_or_path, self)
    end

    def node(name_or_path : String, type : T.class) : T forall T
      n = Expressions.resolve_node!(name_or_path, self)
      if casted = Expressions.cast_node?(n, T)
        return casted
      end
      raise MissingNodeError.new("Node '#{name_or_path}' (found #{n.get_class}) is not a #{T} (required by '#{@fn_name}' on #{caller_description})")
    end

    def node?(name_or_path : String) : Godot::Node?
      clean = name_or_path.strip
      return nil if clean.empty?
      node(clean)
    end

    def node?(name_or_path : String, type : T.class) : T? forall T
      clean = name_or_path.strip
      return nil if clean.empty?
      node(clean, type)
    end

    def nodes(pattern : String) : Array(Godot::Node)
      Expressions.resolve_nodes!(pattern, self)
    end

    def nodes(patterns : Array(String)) : Array(Godot::Node)
      if patterns.empty?
        raise ArgumentError.new("Function '#{@fn_name}' requires at least one target node name or pattern (called on #{caller_description})")
      end
      results = [] of Godot::Node
      seen = Set(UInt64).new
      patterns.each do |pat|
        matched = Expressions.resolve_nodes!(pat, self)
        matched.each do |n|
          if n.alive? && !seen.includes?(n.instance_id)
            seen << n.instance_id
            results << n
          end
        end
      end
      results
    end

    def unpack_node_list(args : Array(Arg), start_idx : Int32, param_name : String) : Array(Godot::Node)
      if start_idx >= args.size
        raise ArgumentError.new("Function '#{@fn_name}' missing required target argument '#{param_name}' (called on #{caller_description})")
      end
      patterns = [] of String
      (start_idx...args.size).each do |i|
        raw = args[i].as_s.strip
        raw.split(',').each do |part|
          clean = part.strip
          patterns << clean unless clean.empty?
        end
      end
      if patterns.empty?
        raise ArgumentError.new("Function '#{@fn_name}' received empty target argument '#{param_name}' (called on #{caller_description})")
      end
      nodes(patterns)
    end

    def unpack_node_list(args : Array(Arg), start_idx : Int32, param_name : String, default_val : Array(Godot::Node)) : Array(Godot::Node)
      return default_val if start_idx >= args.size
      unpack_node_list(args, start_idx, param_name)
    end

    def unpack_node(args : Array(Arg), idx : Int32, type : T.class, param_name : String) : T forall T
      if idx >= args.size
        raise ArgumentError.new("Function '#{@fn_name}' missing required #{T} argument '#{param_name}' at position #{idx + 1} (called on #{caller_description})")
      end
      name = args[idx].as_s.strip
      if name.empty?
        raise ArgumentError.new("Function '#{@fn_name}' received empty node name for '#{param_name}' (called on #{caller_description})")
      end
      node(name, T)
    end

    def unpack_node(args : Array(Arg), idx : Int32, type : T.class, param_name : String, default_val : T?) : T? forall T
      return default_val if idx >= args.size
      name = args[idx].as_s.strip
      return default_val if name.empty?
      node(name, T)
    end

    def unpack_string(args : Array(Arg), idx : Int32, param_name : String) : String
      if idx >= args.size
        raise ArgumentError.new("Function '#{@fn_name}' missing required String argument '#{param_name}' at position #{idx + 1} (called on #{caller_description})")
      end
      args[idx].as_s
    end

    def unpack_string(args : Array(Arg), idx : Int32, _param_name : String, default_val : String?) : String?
      return default_val if idx >= args.size
      args[idx].as_s
    end

    def unpack_int32(args : Array(Arg), idx : Int32, param_name : String) : Int32
      if idx >= args.size
        raise ArgumentError.new("Function '#{@fn_name}' missing required Int32 argument '#{param_name}' at position #{idx + 1} (called on #{caller_description})")
      end
      args[idx].as_i!
    end

    def unpack_int32(args : Array(Arg), idx : Int32, _param_name : String, default_val : Int32?) : Int32?
      return default_val if idx >= args.size
      args[idx].as_i!
    end

    def unpack_int64(args : Array(Arg), idx : Int32, param_name : String) : Int64
      if idx >= args.size
        raise ArgumentError.new("Function '#{@fn_name}' missing required Int64 argument '#{param_name}' at position #{idx + 1} (called on #{caller_description})")
      end
      args[idx].as_i64!
    end

    def unpack_int64(args : Array(Arg), idx : Int32, _param_name : String, default_val : Int64?) : Int64?
      return default_val if idx >= args.size
      args[idx].as_i64!
    end

    def unpack_float32(args : Array(Arg), idx : Int32, param_name : String) : Float32
      if idx >= args.size
        raise ArgumentError.new("Function '#{@fn_name}' missing required Float32 argument '#{param_name}' at position #{idx + 1} (called on #{caller_description})")
      end
      args[idx].as_f!
    end

    def unpack_float32(args : Array(Arg), idx : Int32, _param_name : String, default_val : Float32?) : Float32?
      return default_val if idx >= args.size
      args[idx].as_f!
    end

    def unpack_float64(args : Array(Arg), idx : Int32, param_name : String) : Float64
      if idx >= args.size
        raise ArgumentError.new("Function '#{@fn_name}' missing required Float64 argument '#{param_name}' at position #{idx + 1} (called on #{caller_description})")
      end
      args[idx].as_f64!
    end

    def unpack_float64(args : Array(Arg), idx : Int32, _param_name : String, default_val : Float64?) : Float64?
      return default_val if idx >= args.size
      args[idx].as_f64!
    end

    def unpack_bool(args : Array(Arg), idx : Int32, param_name : String) : Bool
      if idx >= args.size
        raise ArgumentError.new("Function '#{@fn_name}' missing required Bool argument '#{param_name}' at position #{idx + 1} (called on #{caller_description})")
      end
      args[idx].as_bool!
    end

    def unpack_bool(args : Array(Arg), idx : Int32, _param_name : String, default_val : Bool?) : Bool?
      return default_val if idx >= args.size
      args[idx].as_bool!
    end

    def unpack_arg(args : Array(Arg), idx : Int32, param_name : String) : Arg
      if idx >= args.size
        raise ArgumentError.new("Function '#{@fn_name}' missing required argument '#{param_name}' at position #{idx + 1} (called on #{caller_description})")
      end
      args[idx]
    end

    def unpack_arg(args : Array(Arg), idx : Int32, _param_name : String, default_val : Arg?) : Arg?
      return default_val if idx >= args.size
      args[idx]
    end
  end

  alias ProcType = Proc(Context, Array(Arg), Nil)

  @@procs : Hash(String, ProcType) = Hash(String, ProcType).new
  @@node_cache : Hash(String, Godot::Node) = Hash(String, Godot::Node).new
  @@pattern_cache : Hash(String, Array(Godot::Node)) = Hash(String, Array(Godot::Node)).new
  @@cached_player : Godot::Node3D? = nil
  @@builtins_registered : Bool = false
  @@shutdown_hooked : Bool = false
  @@external_registrars = [] of Proc(Nil)
  @@non_node_fns : Set(String) = Set{"load_level", "unload_level", "enter_area", "prune_levels", "print", "log"}
  @@custom_target_extractors = Hash(String, Proc(Array(Arg), Array(String))).new

  class ScheduledTask
    property remaining_sec : Float64
    getter wait_for_level : String
    getter id : String
    getter caller : Godot::Node?
    getter actor : Godot::Node3D?
    getter callback : Proc(Nil)

    def initialize(
      @remaining_sec : Float64,
      @wait_for_level : String,
      @id : String,
      @caller : Godot::Node?,
      @actor : Godot::Node3D?,
      @callback : Proc(Nil)
    )
    end

    def caller_valid? : Bool
      if c = @caller
        c.alive?
      else
        true
      end
    end
  end

  @@scheduled_tasks : Array(ScheduledTask) = [] of ScheduledTask

  def register_extension(&block : -> Nil) : Void
    if @@builtins_registered
      block.call
    else
      @@external_registrars << block
    end
  end

  def register_non_node_fn!(*names : String) : Void
    names.each { |n| @@non_node_fns << n.strip unless n.strip.empty? }
  end

  def register_custom_target_extractor(fn_name : String, &block : Array(Arg) -> Array(String)) : Void
    @@custom_target_extractors[fn_name.strip] = block
  end

  def procs : Hash(String, ProcType)
    unless @@shutdown_hooked
      @@shutdown_hooked = true
      Godot::Bridge.register_shutdown_callback do
        Expressions.clear_node_cache!
        Expressions.clear_timers!
      end
    end
    ensure_builtins!
    @@procs
  end

  def schedule_after(
    delay_sec : Float64,
    wait_for_level : String = "",
    id : String = "",
    caller : Godot::Node? = nil,
    actor : Godot::Node3D? = nil,
    &callback : -> Nil
  ) : Bool
    clean_id = id.strip
    return false if !clean_id.empty? && has_scheduled_task?(clean_id)
    @@scheduled_tasks << ScheduledTask.new(
      remaining_sec: Math.max(0.0, delay_sec),
      wait_for_level: wait_for_level.strip,
      id: clean_id,
      caller: caller,
      actor: actor,
      callback: callback
    )
    true
  end

  def has_scheduled_task?(id : String) : Bool
    clean_id = id.strip
    return false if clean_id.empty?
    @@scheduled_tasks.reject! { |t| !t.caller_valid? }
    @@scheduled_tasks.any? { |t| t.id == clean_id }
  end

  def cancel_scheduled_task!(id : String) : Int32
    clean_id = id.strip
    return 0 if clean_id.empty?
    before = @@scheduled_tasks.size
    @@scheduled_tasks.reject! { |t| t.id == clean_id }
    before - @@scheduled_tasks.size
  end

  def scheduled_task_count : Int32
    @@scheduled_tasks.reject! { |t| !t.caller_valid? }
    @@scheduled_tasks.size
  end

  def clear_timers! : Void
    @@scheduled_tasks.clear
  end

  def tick_timers!(delta : Float64) : Int32
    return 0 if @@scheduled_tasks.empty? || delta < 0.0

    ready_tasks = [] of ScheduledTask
    still_pending = [] of ScheduledTask

    @@scheduled_tasks.each do |task|
      next unless task.caller_valid?
      task.remaining_sec = Math.max(0.0, task.remaining_sec - delta)
      if task.remaining_sec <= 1e-6
        if !task.wait_for_level.empty?
          ref_node = (task.caller && task.caller.not_nil!.alive?) ? task.caller : task.actor
          mgr = Areas.instance_or_find(ref_node)
          if mgr && mgr.alive?
            if mgr.is_level_loaded?(task.wait_for_level)
              ready_tasks << task
            elsif mgr.is_level_loading?(task.wait_for_level)
              still_pending << task
            end
          end
        else
          ready_tasks << task
        end
      else
        still_pending << task
      end
    end

    @@scheduled_tasks = still_pending

    fired = 0
    ready_tasks.each do |task|
      next unless task.caller_valid?
      begin
        task.callback.call
        fired += 1
      rescue ex : Exception
        task_label = task.id.empty? ? "after" : task.id
        Godot.printerr("[Expressions] Unhandled error in scheduled task '#{task_label}': #{ex.message}")
      end
    end
    fired
  end

  def node_cache : Hash(String, Godot::Node)
    @@node_cache
  end

  def pattern_cache : Hash(String, Array(Godot::Node))
    @@pattern_cache
  end

  def clear_node_cache! : Void
    @@node_cache.clear
    @@pattern_cache.clear
    @@cached_player = nil
  end

  def invalidate_pattern_cache! : Void
    @@pattern_cache.clear
  end

  def register(name : String, proc : ProcType) : Void
    @@procs[name.strip] = proc
  end

  def register(name : String, &block : Context, Array(Arg) -> Nil) : Void
    @@procs[name.strip] = block
  end

  def unregister(name : String) : Bool
    !@@procs.delete(name.strip).nil?
  end

  def has_proc?(name : String) : Bool
    ensure_builtins!
    @@procs.has_key?(name.strip)
  end

  def has?(name : String) : Bool
    has_proc?(name)
  end

  def cast_node?(node : Godot::Node?, type : T.class) : T? forall T
    return nil unless node && node.alive?
    if direct = node.as?(T)
      return direct
    end
    if inst = Godot::Bridge.find_alive_instance(node.pointer)
      if casted = inst.as?(T)
        return casted
      end
    end
    node.godot_as?(T)
  end

  def canonical_node(node : Godot::Node) : Godot::Node
    if inst = Godot::Bridge.find_alive_instance(node.pointer)
      if n = inst.as?(Godot::Node)
        return n if n.alive?
      end
    end
    node
  end

  def top_root_of(node : Godot::Node?) : Godot::Node?
    return nil unless node && node.alive?
    curr : Godot::Node = node
    while p = curr.get_parent
      break unless p.alive?
      curr = p
    end
    curr
  end

  def cached_node_valid?(cached : Godot::Node?, reference_node : Godot::Node? = nil) : Bool
    return false unless cached && cached.alive?
    if ref = reference_node
      if ref.alive?
        return false if ref.is_inside_tree != cached.is_inside_tree
        top_c = top_root_of(cached)
        top_r = top_root_of(ref)
        if top_c && top_r
          return top_c.pointer == top_r.pointer
        end
      end
    end
    true
  end

  def collect_search_roots(context_node : Godot::Node?) : Array(Godot::Node)
    roots = [] of Godot::Node
    seen = Set(UInt64).new

    add_root = ->(r : Godot::Node?) do
      if r && r.alive? && !seen.includes?(r.instance_id)
        seen << r.instance_id
        roots << r
      end
    end

    if cn = context_node
      if cn.alive?
        if p = cn.get_parent
          add_root.call(p)
          if gp = p.get_parent
            add_root.call(gp)
            if map_sib = gp.get_node_or_null("Map")
              add_root.call(map_sib)
            end
          end
        end
        add_root.call(cn.get_owner)
        curr : Godot::Node? = cn.get_parent
        while curr && curr.alive?
          add_root.call(curr)
          curr = curr.get_parent
        end
        if cn.is_inside_tree
          if tree = cn.get_tree
            add_root.call(tree.get_current_scene)
            if Helpers.scene_authoring_mode?(cn)
              add_root.call(tree.get_edited_scene_root)
            end
            add_root.call(tree.get_root)
          end
        end
      end
    end

    if mgr = Areas.instance_or_find(context_node)
      add_root.call(mgr)
    end

    roots
  end

  private def node_uid(node : Godot::Node) : UInt64
    node.pointer.null? ? node.object_id : node.instance_id
  end

  def find_and_retain_player(context_node : Godot::Node? = nil) : Godot::Node3D?
    if cached = @@cached_player
      if cached_node_valid?(cached, context_node)
        return cached
      else
        @@cached_player = nil
      end
    end

    if found = SolvinTrenchbroom::Hooks.find_player(context_node)
      if found.alive?
        canon = canonical_node(found).as?(Godot::Node3D) || found
        @@cached_player = canon
        return canon
      end
    end
    nil
  end

  private def fast_find_single_in_root(
    root : Godot::Node,
    clean : String,
    is_wildcard : Bool,
    searched_subtrees : Set(UInt64)
  ) : Godot::Node?
    return nil unless root.alive?

    if !is_wildcard
      return root if root.get_name.to_s == clean

      if direct = root.get_node_or_null(clean)
        return direct if direct.alive?
      end

      if !clean.includes?('/')
        if map_direct = root.get_node_or_null("Map/#{clean}")
          return map_direct if map_direct.alive?
        end

        if root.is_a?(Areas) || (!root.pointer.null? && root.godot_as?(Areas))
          root.children.each do |lvl|
            next unless lvl.alive?
            lvl_uid = node_uid(lvl)
            next if searched_subtrees.includes?(lvl_uid)
            if m_hit = lvl.get_node_or_null("Map/#{clean}")
              return m_hit if m_hit.alive?
            end
            if l_hit = lvl.get_node_or_null(clean)
              return l_hit if l_hit.alive?
            end
            if f_hit = lvl.find_child(clean, true, false)
              return f_hit if f_hit.alive?
            end
            searched_subtrees << lvl_uid
          end
          searched_subtrees << node_uid(root)
          return nil
        end

        ruid = node_uid(root)
        return nil if searched_subtrees.includes?(ruid)

        if !root.pointer.null? && searched_subtrees.size > 0
          all_children_checked = true
          root.children.each do |ch|
            next unless ch.alive?
            ch_uid = node_uid(ch)
            next if searched_subtrees.includes?(ch_uid)
            all_children_checked = false
            return ch if ch.get_name.to_s == clean
            if c_direct = ch.get_node_or_null(clean)
              return c_direct if c_direct.alive?
            end
            if c_found = ch.find_child(clean, true, false)
              return c_found if c_found.alive?
            end
            searched_subtrees << ch_uid
          end
          searched_subtrees << ruid
          return nil if all_children_checked || searched_subtrees.includes?(ruid)
        end

        found = root.find_child(clean, true, false)
        searched_subtrees << ruid
        return found if found && found.alive?
        return nil
      end
    elsif !clean.includes?('/') && !root.pointer.null?
      ruid = node_uid(root)
      return nil if searched_subtrees.includes?(ruid)
      found_w = root.find_child(clean, true, false)
      searched_subtrees << ruid
      return found_w if found_w && found_w.alive?
      return nil
    end

    query_pat = clean.includes?('/') ? clean : "**/#{clean}"
    (root * query_pat).each do |matched|
      return matched if matched.alive?
    end
    nil
  end

  def resolve_node!(name_or_path : String, ctx : Context) : Godot::Node
    clean = name_or_path.strip
    if clean.empty?
      raise ArgumentError.new("Empty node name passed to '#{ctx.fn_name}' on #{ctx.caller_description}")
    end

    low = clean.downcase
    if low == "self" || low == "caller"
      return ctx.caller!
    elsif low == "player" || low == "actor"
      return ctx.actor!
    end

    ref_node = ctx.caller || ctx.actor

    if cached = @@node_cache[clean]?
      if cached_node_valid?(cached, ref_node)
        return canonical_node(cached)
      else
        @@node_cache.delete(clean)
      end
    end

    is_wildcard = clean.includes?('*') || clean.includes?('?')
    roots = collect_search_roots(ref_node)

    if !is_wildcard
      roots.each do |root|
        next unless root.alive?
        if root.get_name.to_s == clean
          canon0 = canonical_node(root)
          @@node_cache[clean] = canon0
          return canon0
        end
        if direct = root.get_node_or_null(clean)
          if direct.alive?
            canon1 = canonical_node(direct)
            @@node_cache[clean] = canon1
            return canon1
          end
        end
        if !clean.includes?('/')
          if map_direct = root.get_node_or_null("Map/#{clean}")
            if map_direct.alive?
              canon2 = canonical_node(map_direct)
              @@node_cache[clean] = canon2
              return canon2
            end
          end
          if root.is_a?(Areas) || (!root.pointer.null? && Godot::Bridge.object_is_class(root.pointer, "Areas"))
            root.children.each do |lvl|
              next unless lvl.alive?
              if m_hit = lvl.get_node_or_null("Map/#{clean}")
                if m_hit.alive?
                  canon3 = canonical_node(m_hit)
                  @@node_cache[clean] = canon3
                  return canon3
                end
              end
              if l_hit = lvl.get_node_or_null(clean)
                if l_hit.alive?
                  canon4 = canonical_node(l_hit)
                  @@node_cache[clean] = canon4
                  return canon4
                end
              end
            end
          end
        end
      end
    end

    searched_subtrees = Set(UInt64).new
    roots.each do |root|
      next unless root.alive?
      if matched = fast_find_single_in_root(root, clean, is_wildcard, searched_subtrees)
        canon = canonical_node(matched)
        @@node_cache[clean] = canon unless is_wildcard
        return canon
      end
    end

    raise MissingNodeError.new(
      "Scene node '#{clean}' is not loaded or does not exist in the scene tree (invoked by '#{ctx.fn_name}' in #{ctx.signal_name} on #{ctx.caller_description})"
    )
  end

  def resolve_nodes!(pattern : String, ctx : Context) : Array(Godot::Node)
    clean = pattern.strip
    if clean.empty?
      raise ArgumentError.new("Empty target pattern passed to '#{ctx.fn_name}' on #{ctx.caller_description}")
    end

    if clean.includes?(',')
      parts = clean.split(',').map(&.strip).reject(&.empty?)
      return ctx.nodes(parts)
    end

    low = clean.downcase
    if low == "self" || low == "caller"
      return [ctx.caller!.as(Godot::Node)]
    elsif low == "player" || low == "actor"
      return [ctx.actor!.as(Godot::Node)]
    end

    ref_node = ctx.caller || ctx.actor
    is_wildcard = clean.includes?('*') || clean.includes?('?')

    return [resolve_node!(clean, ctx)] unless is_wildcard

    if cached_list = @@pattern_cache[clean]?
      if !cached_list.empty? && cached_list.all? { |n| cached_node_valid?(n, ref_node) }
        return cached_list.map { |n| canonical_node(n) }
      else
        @@pattern_cache.delete(clean)
      end
    end

    results = [] of Godot::Node
    seen = Set(UInt64).new
    roots = collect_search_roots(ref_node)
    query_pat = clean.includes?('/') ? clean : "**/#{clean}"

    roots.each do |root|
      next unless root.alive?
      (root * query_pat).each do |matched|
        if matched.alive? && !seen.includes?(matched.instance_id)
          seen << matched.instance_id
          canon = canonical_node(matched)
          results << canon
          @@node_cache[canon.get_name.to_s] = canon
        end
      end
    end

    if results.empty?
      raise MissingNodeError.new(
        "No scene nodes matching pattern '#{clean}' are loaded in the scene tree (invoked by '#{ctx.fn_name}' in #{ctx.signal_name} on #{ctx.caller_description})"
      )
    end

    @@pattern_cache[clean] = results
    results
  end

  def parse(expr : String) : Array(Call)
    calls = [] of Call
    return calls if expr.strip.empty?

    statements = split_top_level(expr, ';', '\n')
    statements.each do |stmt|
      clean = stmt.strip
      next if clean.empty?

      open_idx = clean.index('(')
      if open_idx.nil?
        if !valid_identifier?(clean)
          raise SyntaxError.new("Invalid function name '#{clean}' in expression '#{expr}'")
        end
        calls << Call.new(clean, [] of Arg)
        next
      end

      if !clean.ends_with?(')')
        raise SyntaxError.new("Missing closing ')' in expression statement '#{clean}'")
      end

      fn_name = clean[0...open_idx].strip
      if fn_name.empty? || !valid_identifier?(fn_name)
        raise SyntaxError.new("Invalid function name '#{fn_name}' in expression '#{expr}'")
      end

      inner = clean[(open_idx + 1)...(clean.size - 1)]
      args = parse_arguments(inner)
      calls << Call.new(fn_name, args)
    end

    calls
  end

  def run(
    expr : String,
    caller : Godot::Node? = nil,
    actor : Godot::Node3D? = nil,
    signal_name : String = "",
    signal_args : Array(Arg) = [] of Arg
  ) : Int32
    clean = expr.strip
    return 0 if clean.empty?

    ensure_builtins!
    calls = parse(clean)
    return 0 if calls.empty?

    ctx = Context.new(
      caller: caller,
      actor: actor,
      signal_name: signal_name,
      signal_args: signal_args
    )

    executed = 0
    calls.each do |call|
      proc = @@procs[call.name]?
      if !proc
        raise UnknownFunctionError.new(
          "Unknown expression function '#{call.name}' in '#{expr}' (called by #{ctx.caller_description} in #{signal_name})"
        )
      end
      ctx.fn_name = call.name
      proc.call(ctx, call.args)
      executed += 1
    end
    executed
  end

  @@last_bool : Bool = false
  @@last_int : Int32 = 0

  def last_bool : Bool
    @@last_bool
  end

  def set_last_bool!(val : Bool) : Bool
    @@last_bool = val
  end

  def last_int : Int32
    @@last_int
  end

  def set_last_int!(val : Int32) : Int32
    @@last_int = val
  end

  def extract_target_patterns(*expressions : String) : Array(String)
    ensure_builtins!
    patterns = [] of String
    expressions.each do |expr|
      next if expr.strip.empty?
      calls = parse(expr) rescue next
      calls.each do |c|
        next if @@non_node_fns.includes?(c.name)
        if c.name == "after"
          if c.args.size >= 2
            extract_target_patterns(c.args[1].as_s).each do |sub_pat|
              patterns << sub_pat unless patterns.includes?(sub_pat)
            end
          end
        elsif extractor = @@custom_target_extractors[c.name]?
          extractor.call(c.args).each do |s|
            patterns << s unless s.empty? || s == "self" || s == "caller" || s == "player" || s == "actor" || patterns.includes?(s)
          end
        else
          c.args.each do |a|
            a.as_s.split(',').each do |part|
              s = part.strip
              next if s.empty? || s == "self" || s == "caller" || s == "player" || s == "actor"
              next if s == "true" || s == "false" || s.to_f64?
              patterns << s unless patterns.includes?(s)
            end
          end
        end
      end
    end
    patterns
  end

  def extract_target_names(*expressions : String) : Array(String)
    extract_target_patterns(*expressions)
  end

  def resolve_gizmo_targets(caller : Godot::Node, *expressions : String) : Array(Godot::Node3D)
    results = [] of Godot::Node3D
    return results unless caller.alive?
    patterns = extract_target_patterns(*expressions)
    return results if patterns.empty?

    seen = Set(UInt64).new
    roots = collect_search_roots(caller)
    roots.each do |root|
      next unless root.alive?
      patterns.each do |pat|
        if !pat.includes?('*') && !pat.includes?('?')
          if direct = root.get_node_or_null(pat)
            if direct.alive? && direct.pointer != caller.pointer && !seen.includes?(direct.instance_id)
              if n3d = direct.godot_as?(Godot::Node3D)
                seen << direct.instance_id
                results << n3d
              end
            end
          end
        end
        query_pat = pat.includes?('/') ? pat : "**/#{pat}"
        (root * query_pat).each do |ch|
          if ch.alive? && ch.pointer != caller.pointer && !seen.includes?(ch.instance_id)
            if n3d = ch.godot_as?(Godot::Node3D)
              seen << ch.instance_id
              results << n3d
            end
          end
        end
      end
    end
    results
  end

  def teleport_relative(caller : Godot::Node3D, actor : Godot::Node3D?, dest : Godot::Node3D, ctx : Context) : Bool
    target_actor = actor || ctx.player
    if !target_actor || !target_actor.not_nil!.alive?
      raise MissingNodeError.new("Cannot execute 'teleport': no active actor or player found in scene tree")
    end
    SolvinTrenchbroom::Hooks.teleport_actor_relative!(caller, target_actor.not_nil!, dest)
  end

  def teleport_direct(actor : Godot::Node3D?, dest : Godot::Node3D, ctx : Context) : Bool
    target_actor = actor || ctx.player
    if !target_actor || !target_actor.not_nil!.alive?
      raise MissingNodeError.new("Cannot execute 'teleport_to': no active actor or player found in scene tree")
    end
    SolvinTrenchbroom::Hooks.teleport_actor_direct!(target_actor.not_nil!, dest)
  end

  private def valid_identifier?(name : String) : Bool
    return false if name.empty?
    name.each_char_with_index do |ch, idx|
      if idx == 0
        return false unless ch.ascii_letter? || ch == '_'
      else
        return false unless ch.ascii_alphanumeric? || ch == '_'
      end
    end
    true
  end

  private def split_top_level(input : String, sep1 : Char, sep2 : Char = '\0') : Array(String)
    parts = [] of String
    buf = String::Builder.new
    depth = 0
    in_quote : Char? = nil
    escaped = false

    input.each_char do |ch|
      if escaped
        buf << ch
        escaped = false
        next
      end
      if ch == '\\' && !in_quote.nil?
        buf << ch
        escaped = true
        next
      end
      if q = in_quote
        buf << ch
        in_quote = nil if ch == q
        next
      end
      if ch == '"' || ch == '\''
        in_quote = ch
        buf << ch
        next
      end
      if ch == '('
        depth += 1
        buf << ch
      elsif ch == ')'
        depth -= 1
        raise SyntaxError.new("Unexpected ')' in expression '#{input}'") if depth < 0
        buf << ch
      elsif depth == 0 && (ch == sep1 || (sep2 != '\0' && ch == sep2))
        parts << buf.to_s
        buf = String::Builder.new
      else
        buf << ch
      end
    end

    raise SyntaxError.new("Unterminated string literal in expression '#{input}'") if !in_quote.nil?
    raise SyntaxError.new("Unclosed '(' in expression '#{input}'") if depth != 0

    tail = buf.to_s
    parts << tail unless tail.empty?
    parts
  end

  private def parse_arguments(inner : String) : Array(Arg)
    args = [] of Arg
    return args if inner.strip.empty?

    raw_parts = split_top_level(inner, ',')
    raw_parts.each do |part|
      token = part.strip
      next if token.empty?
      if token.size >= 2 && ((token.starts_with?('"') && token.ends_with?('"')) || (token.starts_with?('\'') && token.ends_with?('\'')))
        unquoted = token[1...(token.size - 1)].gsub("\\\"", "\"").gsub("\\'", "'").gsub("\\\\", "\\")
        args << Arg.new(unquoted, true)
      else
        args << Arg.new(token, false)
      end
    end
    args
  end
end

macro expr_fn(signature, &block)
  {% if signature.is_a?(Def) %}
    {% fn_name = signature.name.stringify %}
    {% params = signature.args %}
    {% body = signature.body %}
  {% elsif signature.is_a?(Call) %}
    {% fn_name = signature.name.stringify %}
    {% params = signature.args %}
    {% body = block.body %}
  {% else %}
    {% raise "expr_fn expects `expr_fn name(params...) do ... end` or `expr_fn def name(params...) ... end`" %}
  {% end %}

  ::Expressions.register({{fn_name}}) do |__ctx, __args|
    ctx = __ctx
    context = __ctx
    caller = __ctx.caller
    actor = __ctx.actor_or_player
    player = __ctx.player
    signal_name = __ctx.signal_name
    signal_args = __ctx.signal_args
    raw_args = __args
    {% pos_idx = 0 %}
    {% for param in params %}
      {% if param.is_a?(TypeDeclaration) %}
        {% p_name = param.var.id %}
        {% p_type = param.type %}
        {% has_default = !param.value.is_a?(Nop) %}
        {% p_default = param.value %}
      {% elsif param.is_a?(Arg) %}
        {% p_name = param.internal_name.id %}
        {% p_type = param.restriction.is_a?(Nop) ? nil : param.restriction %}
        {% has_default = !param.default_value.is_a?(Nop) %}
        {% p_default = param.default_value %}
      {% elsif param.is_a?(Assign) %}
        {% p_name = param.target.id %}
        {% p_type = nil %}
        {% has_default = true %}
        {% p_default = param.value %}
      {% elsif param.is_a?(Call) || param.is_a?(Var) %}
        {% p_name = param.id %}
        {% p_type = nil %}
        {% has_default = false %}
        {% p_default = nil %}
      {% else %}
        {% raise "Unsupported parameter syntax in expr_fn #{fn_name}: #{param}" %}
      {% end %}

      {% p_name_str = p_name.stringify %}
      {% p_type_str = p_type ? p_type.stringify.gsub(/\s+/, "") : "" %}
      {% is_nilable = p_type.is_a?(Union) || p_type_str.ends_with?("?") || p_type_str.includes?("::Nil") || p_type_str.includes?("|Nil") %}

      {% if p_name_str == "ctx" || p_name_str == "context" %}
        {{p_name}} = __ctx
      {% elsif p_name_str == "caller" %}
        {% if p_type == nil || p_type_str == "Godot::Node?" || p_type_str == "Node?" %}
          {{p_name}} = __ctx.caller
        {% elsif p_type_str == "Godot::Node" || p_type_str == "Node" %}
          {{p_name}} = __ctx.caller!
        {% elsif is_nilable %}
          {% base_t = p_type.is_a?(Union) ? p_type.types.first : p_type %}
          {{p_name}} = __ctx.caller_as?({{base_t}})
        {% else %}
          {{p_name}} = __ctx.caller_as!({{p_type}})
        {% end %}
      {% elsif p_name_str == "actor" %}
        {% if p_type == nil || p_type_str == "Godot::Node3D?" || p_type_str == "Node3D?" || p_type_str == "Godot::Node?" || p_type_str == "Node?" %}
          {{p_name}} = __ctx.actor_or_player
        {% elsif p_type_str == "Godot::Node3D" || p_type_str == "Node3D" || p_type_str == "Godot::Node" || p_type_str == "Node" %}
          {{p_name}} = __ctx.actor!
        {% elsif is_nilable %}
          {% base_t = p_type.is_a?(Union) ? p_type.types.first : p_type %}
          {{p_name}} = __ctx.actor_as?({{base_t}})
        {% else %}
          {{p_name}} = __ctx.actor_as!({{p_type}})
        {% end %}
      {% elsif p_name_str == "player" %}
        {% if p_type == nil || p_type_str == "Godot::Node3D?" || p_type_str == "Node3D?" || p_type_str == "Godot::Node?" || p_type_str == "Node?" %}
          {{p_name}} = __ctx.player
        {% elsif p_type_str == "Godot::Node3D" || p_type_str == "Node3D" || p_type_str == "Godot::Node" || p_type_str == "Node" %}
          {{p_name}} = __ctx.player!
        {% elsif is_nilable %}
          {% base_t = p_type.is_a?(Union) ? p_type.types.first : p_type %}
          {{p_name}} = __ctx.player_as?({{base_t}})
        {% else %}
          {{p_name}} = __ctx.player_as!({{p_type}})
        {% end %}
      {% elsif p_name_str == "signal_name" %}
        {{p_name}} = __ctx.signal_name
      {% elsif p_name_str == "signal_args" %}
        {{p_name}} = __ctx.signal_args
      {% elsif p_name_str == "raw_args" || p_name_str == "args" %}
        {{p_name}} = __args
      {% else %}
        {% if p_type_str == "Array(Godot::Node)" || p_type_str == "Array(Node)" %}
          {% if has_default %}
            {{p_name}} = __ctx.unpack_node_list(__args, {{pos_idx}}, {{p_name_str}}, {{p_default}})
          {% else %}
            {{p_name}} = __ctx.unpack_node_list(__args, {{pos_idx}}, {{p_name_str}})
          {% end %}
        {% elsif p_type == nil || p_type_str == "String" || p_type_str == "String?" %}
          {% if has_default %}
            {{p_name}} = __ctx.unpack_string(__args, {{pos_idx}}, {{p_name_str}}, {{p_default}})
          {% elsif is_nilable %}
            {{p_name}} = __ctx.unpack_string(__args, {{pos_idx}}, {{p_name_str}}, nil)
          {% else %}
            {{p_name}} = __ctx.unpack_string(__args, {{pos_idx}}, {{p_name_str}})
          {% end %}
        {% elsif p_type_str == "Int32" || p_type_str == "Int32?" %}
          {% if has_default %}
            {{p_name}} = __ctx.unpack_int32(__args, {{pos_idx}}, {{p_name_str}}, {{p_default}})
          {% elsif is_nilable %}
            {{p_name}} = __ctx.unpack_int32(__args, {{pos_idx}}, {{p_name_str}}, nil)
          {% else %}
            {{p_name}} = __ctx.unpack_int32(__args, {{pos_idx}}, {{p_name_str}})
          {% end %}
        {% elsif p_type_str == "Int64" || p_type_str == "Int64?" %}
          {% if has_default %}
            {{p_name}} = __ctx.unpack_int64(__args, {{pos_idx}}, {{p_name_str}}, {{p_default}})
          {% elsif is_nilable %}
            {{p_name}} = __ctx.unpack_int64(__args, {{pos_idx}}, {{p_name_str}}, nil)
          {% else %}
            {{p_name}} = __ctx.unpack_int64(__args, {{pos_idx}}, {{p_name_str}})
          {% end %}
        {% elsif p_type_str == "Float32" || p_type_str == "Float32?" %}
          {% if has_default %}
            {{p_name}} = __ctx.unpack_float32(__args, {{pos_idx}}, {{p_name_str}}, {{p_default}})
          {% elsif is_nilable %}
            {{p_name}} = __ctx.unpack_float32(__args, {{pos_idx}}, {{p_name_str}}, nil)
          {% else %}
            {{p_name}} = __ctx.unpack_float32(__args, {{pos_idx}}, {{p_name_str}})
          {% end %}
        {% elsif p_type_str == "Float64" || p_type_str == "Float64?" %}
          {% if has_default %}
            {{p_name}} = __ctx.unpack_float64(__args, {{pos_idx}}, {{p_name_str}}, {{p_default}})
          {% elsif is_nilable %}
            {{p_name}} = __ctx.unpack_float64(__args, {{pos_idx}}, {{p_name_str}}, nil)
          {% else %}
            {{p_name}} = __ctx.unpack_float64(__args, {{pos_idx}}, {{p_name_str}})
          {% end %}
        {% elsif p_type_str == "Bool" || p_type_str == "Bool?" %}
          {% if has_default %}
            {{p_name}} = __ctx.unpack_bool(__args, {{pos_idx}}, {{p_name_str}}, {{p_default}})
          {% elsif is_nilable %}
            {{p_name}} = __ctx.unpack_bool(__args, {{pos_idx}}, {{p_name_str}}, nil)
          {% else %}
            {{p_name}} = __ctx.unpack_bool(__args, {{pos_idx}}, {{p_name_str}})
          {% end %}
        {% elsif p_type_str == "Expressions::Arg" || p_type_str == "Arg" || p_type_str == "Expressions::Arg?" || p_type_str == "Arg?" %}
          {% if has_default %}
            {{p_name}} = __ctx.unpack_arg(__args, {{pos_idx}}, {{p_name_str}}, {{p_default}})
          {% elsif is_nilable %}
            {{p_name}} = __ctx.unpack_arg(__args, {{pos_idx}}, {{p_name_str}}, nil)
          {% else %}
            {{p_name}} = __ctx.unpack_arg(__args, {{pos_idx}}, {{p_name_str}})
          {% end %}
        {% else %}
          {% if is_nilable %}
            {% base_t = p_type.is_a?(Union) ? p_type.types.first : p_type %}
            {% if has_default %}
              {{p_name}} = __ctx.unpack_node(__args, {{pos_idx}}, {{base_t}}, {{p_name_str}}, {{p_default}})
            {% else %}
              {{p_name}} = __ctx.unpack_node(__args, {{pos_idx}}, {{base_t}}, {{p_name_str}}, nil)
            {% end %}
          {% else %}
            {% if has_default %}
              {{p_name}} = __ctx.unpack_node(__args, {{pos_idx}}, {{p_type}}, {{p_name_str}}, {{p_default}})
            {% else %}
              {{p_name}} = __ctx.unpack_node(__args, {{pos_idx}}, {{p_type}}, {{p_name_str}})
            {% end %}
          {% end %}
        {% end %}
        {% pos_idx = pos_idx + 1 %}
      {% end %}
    {% end %}
    {{body}}
    nil
  end
end

{% ::Godot::CUSTOM_EXPORT_MACROS["signal_expr"] = "" %}

module Godot
  class ClassRegistry
    def self.normalize_entry_properties(entry : Entry) : Void
      previous_def(entry)
      entry.properties.each_with_index do |p, idx|
        if p.variant_type == 4 && p.hint == 2_u32 && p.hint_string.empty?
          p.hint = 0_u32
          entry.properties[idx] = p
        end
      end
    end
  end
end

macro signal_expr(prop_name, default_value = "")
  @[Export]
  property {{prop_name.id}} : String = {{default_value}}

  def run_{{prop_name.id}}(actor : Godot::Node3D? = nil, *sig_args) : Int32
    expr = @{{prop_name.id}}
    return 0 if expr.strip.empty?
    packed_args = [] of ::Expressions::Arg
    sig_args.each do |a|
      packed_args << ::Expressions::Arg.from_value(a)
    end
    begin
      ::Expressions.run(expr, self, actor, {{prop_name.id.stringify}}, packed_args)
    rescue ex : Exception
      ::Godot.printerr("[Expressions] Error in #{self.class.name}##{{{prop_name.id.stringify}}} ('#{expr}'): #{ex.message}")
      0
    end
  end
end

module Expressions
  def ensure_builtins! : Void
    return if @@builtins_registered
    @@builtins_registered = true

    expr_fn show(targets : Array(Godot::Node)) do
      targets.each { |t| Helpers.turn_on(t) }
    end

    expr_fn turn_on(targets : Array(Godot::Node)) do
      targets.each { |t| Helpers.turn_on(t) }
    end

    expr_fn hide(targets : Array(Godot::Node)) do
      targets.each { |t| Helpers.turn_off(t) }
    end

    expr_fn turn_off(targets : Array(Godot::Node)) do
      targets.each { |t| Helpers.turn_off(t) }
    end

    expr_fn toggle(targets : Array(Godot::Node)) do
      targets.each { |t| Helpers.toggle(t) }
    end

    expr_fn rebuild(caller : Godot::Node?, targets : Array(Godot::Node) = [] of Godot::Node) do
      if targets.empty?
        if c = caller
          Helpers.rebuild(c)
        end
      else
        targets.each { |t| Helpers.rebuild(t) }
      end
    end

    expr_fn open(targets : Array(Godot::Node)) do
      targets.each do |t|
        if t.has_method("open")
          t.call("open")
        else
          Helpers.turn_on(t)
        end
      end
    end

    expr_fn close(targets : Array(Godot::Node)) do
      targets.each do |t|
        if t.has_method("close")
          t.call("close")
        else
          Helpers.turn_off(t)
        end
      end
    end

    expr_fn teleport(ctx : Expressions::Context, caller : Godot::Node3D, actor : Godot::Node3D?, dest : Godot::Node3D) do
      Expressions.teleport_relative(caller, actor, dest, ctx)
    end

    expr_fn teleport_to(ctx : Expressions::Context, actor : Godot::Node3D?, dest : Godot::Node3D) do
      Expressions.teleport_direct(actor, dest, ctx)
    end

    expr_fn load_level(caller : Godot::Node?, level_name : String) do
      if mgr = Areas.instance_or_find(caller)
        mgr.load_child_level(level_name)
      else
        raise Expressions::MissingNodeError.new("Areas manager is not present in the scene tree (in 'load_level(#{level_name})')")
      end
    end

    expr_fn unload_level(caller : Godot::Node?, level_name : String) do
      if mgr = Areas.instance_or_find(caller)
        mgr.unload_level(level_name)
      else
        raise Expressions::MissingNodeError.new("Areas manager is not present in the scene tree (in 'unload_level(#{level_name})')")
      end
    end

    expr_fn enter_area(caller : Godot::Node?, level_name : String) do
      if mgr = Areas.instance_or_find(caller)
        mgr.enter_area(level_name)
      else
        raise Expressions::MissingNodeError.new("Areas manager is not present in the scene tree (in 'enter_area(#{level_name})')")
      end
    end

    expr_fn prune_levels(caller : Godot::Node, keep_name : String = "") do
      curr : Godot::Node? = caller
      found_level : Level? = nil
      while curr && curr.alive?
        if lvl = Expressions.cast_node?(curr, Level)
          found_level = lvl
          break
        end
        curr = curr.get_parent
      end
      if lvl = found_level
        lvl.prune_other_children(keep_name)
      else
        raise Expressions::MissingNodeError.new("Caller '#{caller.get_name}' is not inside a Level node (in 'prune_levels')")
      end
    end

    expr_fn interact(actor : Godot::Node3D?, targets : Array(Godot::Node)) do
      targets.each do |t|
        if inter = Expressions.cast_node?(t, Interactable)
          inter.interact(actor)
        elsif t.has_method("interact")
          t.call("interact")
        else
          raise Expressions::ArgumentError.new("Node '#{t.get_name}' is not Interactable (in 'interact')")
        end
      end
    end

    expr_fn after(caller : Godot::Node?, actor : Godot::Node3D?, seconds : Float64, then_expr : String, wait_for_level : String = "") do
      clean_then = then_expr.strip
      if !clean_then.empty?
        Expressions.schedule_after(seconds, wait_for_level: wait_for_level, caller: caller, actor: actor) do
          live_caller = (caller && caller.alive?) ? caller : nil
          live_actor = (actor && actor.alive?) ? actor : nil
          Expressions.run(clean_then, caller: live_caller, actor: live_actor, signal_name: "after")
        end
      end
    end

    expr_fn print(caller : Godot::Node?, msg : String) do
      cname = (caller && caller.alive?) ? caller.get_name.to_s : "Expression"
      Godot.print("[#{cname}] #{msg}")
    end

    expr_fn log(caller : Godot::Node?, msg : String) do
      cname = (caller && caller.alive?) ? caller.get_name.to_s : "Expression"
      Godot.print("[#{cname}] #{msg}")
    end

    @@external_registrars.each(&.call)
    @@external_registrars.clear
  end
end
