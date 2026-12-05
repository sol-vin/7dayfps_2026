# Dynamic threaded level streaming (`Areas`, `Level`), TrenchBroom layer discovery (`MapLayerSplitter`),
# and Seam Gate protection (`AreaSeamGate`, `SeamBlockMode`) for `solvin-trenchbroom`.

enum SeamBlockMode
  FORCE_FIELD     = 0
  LOADING_OVERLAY = 1
  BOTH            = 2
end

module MapLayerSplitter
  extend self

  record DiscoveredLayer,
    name : String,
    slug : String,
    tb_id : String,
    omit_from_export : Bool

  def normalize_slug(raw : String) : String
    s = raw.strip.gsub('\\', '/')
    return "" if s.empty?

    if s.ends_with?(".tscn")
      s = s[0, s.size - 5]
    elsif s.ends_with?(".map")
      s = s[0, s.size - 4]
    end

    if slash_idx = s.rindex('/')
      s = s[(slash_idx + 1)..]
    end

    String.build(s.size) do |io|
      prev_dash = false
      s.downcase.each_char do |ch|
        if ch.ascii_alphanumeric? || ch == '_'
          io << ch
          prev_dash = false
        elsif !prev_dash
          io << '-'
          prev_dash = true
        end
      end
    end.strip('-')
  end

  def discover_trenchbroom_layers(map_content : String, include_omitted : Bool = false) : Array(DiscoveredLayer)
    results = [] of DiscoveredLayer
    seen_slugs = Set(String).new

    in_entity = false
    brace_depth = 0
    classname = ""
    tb_type = ""
    tb_name = ""
    tb_id = ""
    omit = false

    map_content.each_line do |raw_line|
      line = raw_line.strip
      next if line.empty? || line.starts_with?("//")

      if line == "{"
        brace_depth += 1
        if brace_depth == 1
          in_entity = true
          classname = ""
          tb_type = ""
          tb_name = ""
          tb_id = ""
          omit = false
        end
        next
      elsif line == "}"
        if brace_depth == 1 && in_entity
          if classname == "func_group" && tb_type == "_tb_layer" && !tb_name.empty? && tb_name != "Default Layer"
            if include_omitted || !omit
              slug = normalize_slug(tb_name)
              if !slug.empty? && !seen_slugs.includes?(slug)
                seen_slugs.add(slug)
                results << DiscoveredLayer.new(name: tb_name, slug: slug, tb_id: tb_id, omit_from_export: omit)
              end
            end
          end
          in_entity = false
        end
        brace_depth = Math.max(0, brace_depth - 1)
        next
      end

      if in_entity && brace_depth == 1 && line.starts_with?('"')
        parts = line.split("\" \"")
        if parts.size >= 2
          key = parts[0].lchop('"')
          val = parts[1].rchop('"')
          case key
          when "classname"                 then classname = val
          when "_tb_type"                  then tb_type = val
          when "_tb_name"                  then tb_name = val
          when "_tb_id"                    then tb_id = val
          when "_tb_layer_omit_from_export" then omit = (val == "1" || val.downcase == "true")
          end
        end
      end
    end

    results
  end
end

@[Tool]
node Level < RebuildHandler do
  @[Export]
  property scene_path : String = ""

  @[Export]
  property adjacent_levels : Array(String) = [] of String

  @[Export]
  property auto_preload_adjacent : Bool = true

  @[Export]
  property persistent_level : Bool = false

  signal level_activated
  signal level_unloading

  def notify_activated! : Void
    emit(level_activated)
  end

  def notify_unloading! : Void
    SolvinTrenchbroom::Hooks.notify_level_unloading!(self)
    emit(level_unloading)
  end

  def initialize(pointer : Void* = Pointer(Void).null)
    super(pointer)
    @rebuild_children = true
  end

  def rebuild : Void
    return unless alive?
    SolvinTrenchbroom::Hooks.notify_before_level_rebuild!(self)
    begin
      super
    ensure
      SolvinTrenchbroom::Hooks.notify_after_level_rebuild!(self) if alive?
    end
  end

  def _ready : Void
    streamed = has_meta("streamed_at_runtime") && (call_bool("get_meta", "streamed_at_runtime") rescue false)
    SolvinTrenchbroom::Hooks.notify_level_ready!(self, streamed)
    if !Helpers.scene_authoring_mode?(self) && @auto_preload_adjacent && !@adjacent_levels.empty?
      call_deferred("preload_adjacent_levels_deferred")
    end
  end

  def preload_adjacent_levels_deferred : Void
    return unless alive? && is_inside_tree
    return if Helpers.scene_authoring_mode?(self)
    preload_adjacent_levels!
  end

  def preload_adjacent_levels! : Int32
    return 0 unless alive?
    mgr = Areas.instance_or_find(self)
    return 0 unless mgr && mgr.alive?
    count = 0
    @adjacent_levels.each do |adj|
      clean = adj.strip
      next if clean.empty?
      count += 1 if mgr.load_child_level(clean)
    end
    count
  end

  def load_child_level(child_level_name : String) : Void
    if mgr = Areas.instance_or_find(self)
      mgr.load_child_level(child_level_name, self)
    end
  end

  def prune_other_children(keep_name : String = "") : Void
    keep_slug = MapLayerSplitter.normalize_slug(keep_name)
    mgr = Areas.instance_or_find(self)
    to_prune = [] of Level
    children.each do |ch|
      next unless ch.alive?
      if lvl = ch.godot_as?(Level)
        next if lvl.persistent_level
        lvl_name = lvl.get_name.to_s
        next if !keep_name.empty? && (lvl_name == keep_name || MapLayerSplitter.normalize_slug(lvl_name) == keep_slug)
        if lvl.get_child_count <= 1 || lvl.get_node_or_null("Map") != nil
          to_prune << lvl
        end
      end
    end
    to_prune.each do |lvl|
      next unless lvl.alive?
      nm = lvl.get_name.to_s
      lvl.notify_unloading!
      remove_child(lvl)
      lvl.queue_free
      mgr.try(&.notify_level_removed!(nm))
    end
    Expressions.clear_node_cache! unless to_prune.empty?
  end
end

@[Tool]
node Areas < Node3D do
  @@instance : Areas? = nil
  @@shutdown_registered : Bool = false

  @[Export]
  property levels_directory : String = "res://scenes/levels"

  @[Export(range: 0.0_f32..10.0_f32, step: 0.25_f32)]
  property simulated_load_delay : Float32 = 0.0_f32

  @[Export(range: 0.5_f32..16.0_f32, step: 0.25_f32)]
  property mount_frame_budget_ms : Float32 = 2.5_f32

  signal level_loaded(level_name : String)
  signal level_unloaded(level_name : String)

  record PendingLoad,
    level_name : String,
    slug : String,
    res_path : String,
    parent_node : Godot::Node,
    requested_at : Float64,
    use_threaded_loader : Bool

  class MountingLevel
    property level_name : String
    property slug : String
    property level_inst : Godot::Node
    property detached_items : Array(Tuple(Godot::Node, Godot::Node, Bool))
    property next_index : Int32 = 0
    property cancelled : Bool = false
    property capabilities : Set(String) = Set(String).new

    def initialize(
      @level_name : String,
      @slug : String,
      @level_inst : Godot::Node,
      @detached_items : Array(Tuple(Godot::Node, Godot::Node, Bool))
    )
    end

    def record_capabilities!(node : Godot::Node) : Void
      return unless node.alive?
      SolvinTrenchbroom::Hooks.detect_node_capabilities!(node, @capabilities)
    end

    def destroy_remaining_detached! : Void
      @cancelled = true
      while @next_index < @detached_items.size
        _parent_n, child_n, _was_owned = @detached_items[@next_index]
        @next_index += 1
        if !child_n.pointer.null? && child_n.alive? && !child_n.is_inside_tree
          child_n.destroy
        end
      end
      @detached_items.clear
    end
  end

  @pending_loads = Hash(String, PendingLoad).new
  @mounting_levels = Hash(String, MountingLevel).new
  @loaded_levels = Set(String).new
  @node_backed_levels = Set(String).new
  @pending_enter_area : String = ""
  @active_area_slug : String = ""
  @elapsed_time : Float64 = 0.0
  @slice_start_usec : Int64 = 0_i64

  def active_area_slug : String
    @active_area_slug
  end

  def mounting_level_count : Int32
    @mounting_levels.size
  end

  def self.ensure_shutdown_hook! : Void
    return if @@shutdown_registered
    @@shutdown_registered = true
    Godot::Bridge.register_shutdown_callback do
      @@instance = nil
    end
  end

  def self.normalize_level_slug(level_name : String) : String
    MapLayerSplitter.normalize_slug(level_name)
  end

  def self.instance_or_find(context : Godot::Node? = nil) : Areas?
    if inst = @@instance
      return inst if inst.alive? && inst.is_inside_tree
    end
    if ctx = context
      top : Godot::Node = ctx
      curr : Godot::Node? = ctx
      while curr && curr.alive?
        return curr.as(Areas) if curr.is_a?(Areas)
        if p = curr.get_parent
          top = p if p.alive?
        end
        curr = curr.get_parent
      end
      if top.alive?
        if direct = top.get_node_or_null("Areas").try(&.godot_as?(Areas))
          return direct if direct.alive?
        end
        (top * "**/Areas").each do |cand|
          if mgr = cand.godot_as?(Areas)
            return mgr if mgr.alive?
          end
        end
      end
    end
    if inst2 = @@instance
      return inst2 if inst2.alive?
    end
    nil
  end

  def _enter_tree : Void
    Areas.ensure_shutdown_hook!
    @@instance = self
  end

  def _ready : Void
    Areas.ensure_shutdown_hook!
    @@instance = self
    scan_existing_levels(search_scope_root)
  end

  def _exit_tree : Void
    cancel_all_mounting_levels!
    if !@pending_loads.empty?
      @pending_loads.each_value { |req| drain_pending_load_token!(req) }
      @pending_loads.clear
    end
    if @@instance.try(&.pointer) == pointer
      @@instance = nil
      Expressions.clear_timers!
    end
  end

  private def drain_pending_load_token!(req : PendingLoad) : Void
    return unless req.use_threaded_loader && Godot::Bridge.init_done?
    begin
      if res = ResourceLoader.load_threaded_get(req.res_path)
        res.destroy if !res.pointer.null? && res.alive? && res.get_reference_count <= 0
      end
    rescue
    end
  end

  private def cancel_all_mounting_levels! : Void
    return if @mounting_levels.empty?
    @mounting_levels.each_value(&.destroy_remaining_detached!)
    @mounting_levels.clear
  end

  private def cancel_mounting_level!(clean : String, slug : String) : Bool
    removed = false
    if m1 = @mounting_levels.delete(clean)
      m1.destroy_remaining_detached!
      removed = true
    end
    if !slug.empty?
      if m2 = @mounting_levels.delete(slug)
        m2.destroy_remaining_detached!
        removed = true
      end
    end
    removed
  end

  def resolve_level_path(level_name : String) : String
    clean = level_name.strip
    return clean if clean.starts_with?("res://") && clean.ends_with?(".tscn")
    base_dir = @levels_directory.rstrip('/')
    exact_path = "#{base_dir}/#{clean}.tscn"
    return exact_path if ResourceLoader.exists(exact_path, "PackedScene")
    slug = MapLayerSplitter.normalize_slug(clean)
    return "#{base_dir}/#{slug}.tscn" unless slug.empty?
    exact_path
  end

  def is_level_loaded?(level_name : String) : Bool
    clean = level_name.strip
    slug = MapLayerSplitter.normalize_slug(clean)
    return false if clean.empty? && slug.empty?
    key = slug.empty? ? clean : slug
    return false if @mounting_levels.has_key?(clean) || (!slug.empty? && @mounting_levels.has_key?(slug))

    if node = find_level_node(search_scope_root, clean)
      if node.alive?
        if node.has_meta("level_mounting_in_progress") && (node.call_bool("get_meta", "level_mounting_in_progress") rescue false)
          return false
        end
        @loaded_levels.add(key)
        @node_backed_levels.add(key)
        return true
      end
    end

    if @node_backed_levels.includes?(key) || @node_backed_levels.includes?(clean)
      @node_backed_levels.delete(clean)
      @node_backed_levels.delete(key)
      @loaded_levels.delete(clean)
      @loaded_levels.delete(key)
      return false
    end

    @loaded_levels.includes?(clean) || (!slug.empty? && @loaded_levels.includes?(slug))
  end

  def is_level_loading?(level_name : String) : Bool
    clean = level_name.strip
    slug = MapLayerSplitter.normalize_slug(clean)
    @pending_loads.has_key?(clean) || (!slug.empty? && @pending_loads.has_key?(slug)) ||
      @mounting_levels.has_key?(clean) || (!slug.empty? && @mounting_levels.has_key?(slug))
  end

  def notify_level_removed!(level_name : String) : Void
    clean = level_name.strip
    slug = MapLayerSplitter.normalize_slug(clean)
    cancel_mounting_level!(clean, slug)
    @loaded_levels.delete(clean)
    @loaded_levels.delete(slug) unless slug.empty?
    @node_backed_levels.delete(clean)
    @node_backed_levels.delete(slug) unless slug.empty?
    @pending_loads.delete(clean)
    @pending_loads.delete(slug) unless slug.empty?
    unloaded_key = slug.empty? ? clean : slug
    SolvinTrenchbroom::Hooks.notify_level_removed!(unloaded_key)
    emit(level_unloaded, unloaded_key)
  end

  def mark_level_loaded!(level_name : String, mounted_info : MountingLevel? = nil) : Void
    clean = level_name.strip
    slug = MapLayerSplitter.normalize_slug(clean)
    key = slug.empty? ? clean : slug
    @pending_loads.delete(clean)
    @pending_loads.delete(slug) unless slug.empty?
    @mounting_levels.delete(clean)
    @mounting_levels.delete(slug) unless slug.empty?
    @loaded_levels.add(key)
    scope = search_scope_root
    lvl_node = find_level_node(scope, clean)
    if node = lvl_node
      @node_backed_levels.add(key) if node.alive?
    end

    Expressions.invalidate_pattern_cache!

    caps = if info = mounted_info
             info.capabilities
           elsif ln = lvl_node
             ln.alive? ? inspect_level_subsystems(ln) : Set(String).new
           else
             Set(String).new
           end

    if ln = lvl_node
      Targetter.flush_deferred_mount_targetters!(ln) if ln.alive?
    end
    SolvinTrenchbroom::Hooks.notify_level_mounted!(self, scope, lvl_node, caps)

    emit(level_loaded, clean)

    if !@pending_enter_area.empty? && @pending_enter_area == key
      target_area = @pending_enter_area
      @pending_enter_area = ""
      enter_area(target_area)
    end
  end

  private def inspect_level_subsystems(level_node : Godot::Node) : Set(String)
    caps = Set(String).new
    scan = uninitialized Proc(Godot::Node, Nil)
    scan = ->(n : Godot::Node) do
      return unless n.alive?
      SolvinTrenchbroom::Hooks.detect_node_capabilities!(n, caps)
      if n.pointer == level_node.pointer || n.get_name.to_s.includes?("Map") || n.is_a?(Level) || n.is_a?(RebuildHandler)
        n.children.each { |ch| scan.call(ch) if ch.alive? }
      end
    end
    scan.call(level_node)
    caps
  end

  def load_child_level(level_name : String, parent_node : Godot::Node? = nil) : Bool
    clean = level_name.strip
    slug = MapLayerSplitter.normalize_slug(clean)
    key = slug.empty? ? clean : slug
    return true if key.empty?
    return false if is_level_loading?(clean)
    return true if @loaded_levels.includes?(key) && is_level_loaded?(clean)
    return true if is_level_loaded?(clean)

    target_parent = parent_node && parent_node.alive? ? parent_node : self
    path = resolve_level_path(clean)
    has_file = ResourceLoader.exists(path, "PackedScene")

    if has_file
      use_sub_threads = {% if flag?(:wasm) || flag?(:web) || flag?(:android) %}false{% else %}true{% end %}
      ResourceLoader.load_threaded_request(path, "PackedScene", use_sub_threads, ResourceLoader::CacheMode::CacheModeReuse)
    end

    @pending_loads[key] = PendingLoad.new(
      level_name: clean,
      slug: key,
      res_path: path,
      parent_node: target_parent,
      requested_at: @elapsed_time,
      use_threaded_loader: has_file
    )
    true
  end

  def unload_level(level_name : String) : Bool
    clean = level_name.strip
    slug = MapLayerSplitter.normalize_slug(clean)
    return false if clean.empty? && slug.empty?

    had_pending = false
    if req1 = @pending_loads.delete(clean)
      drain_pending_load_token!(req1)
      had_pending = true
    end
    if !slug.empty?
      if req2 = @pending_loads.delete(slug)
        drain_pending_load_token!(req2)
        had_pending = true
      end
    end
    had_mounting = cancel_mounting_level!(clean, slug)
    had_manual = @loaded_levels.includes?(clean) || (!slug.empty? && @loaded_levels.includes?(slug))
    scope = search_scope_root
    node = find_level_node(scope, clean)
    if node && node.alive?
      if lvl = node.godot_as?(Level)
        lvl.notify_unloading!
      end
      if p = node.get_parent
        p.remove_child(node) if p.alive?
      end
      node.queue_free
      notify_level_removed!(clean)
      Expressions.clear_node_cache!
      SolvinTrenchbroom::Hooks.notify_level_mounted!(self, scope, nil, Set(String).new)
      return true
    end

    if had_pending || had_mounting || had_manual
      notify_level_removed!(clean)
      return true
    end
    false
  end

  def enter_area(level_name : String) : Bool
    clean = level_name.strip
    slug = MapLayerSplitter.normalize_slug(clean)
    return false if slug.empty?

    @active_area_slug = slug

    if !is_level_loaded?(clean)
      @pending_enter_area = slug
      load_child_level(clean)
      return true
    end

    @pending_enter_area = ""
    target_node = find_level_node(search_scope_root, clean)
    keep_slugs = Set(String).new
    keep_slugs.add(slug)

    if target_lvl = target_node.try(&.godot_as?(Level))
      target_lvl.notify_activated!
      target_lvl.adjacent_levels.each do |adj|
        adj_slug = MapLayerSplitter.normalize_slug(adj)
        if !adj_slug.empty?
          keep_slugs.add(adj_slug)
          load_child_level(adj)
        end
      end
    end

    to_unload = [] of String
    children.each do |ch|
      next unless ch.alive?
      if lvl = ch.godot_as?(Level)
        next if lvl.persistent_level
        ch_slug = MapLayerSplitter.normalize_slug(lvl.get_name.to_s)
        to_unload << lvl.get_name.to_s if !ch_slug.empty? && !keep_slugs.includes?(ch_slug)
      end
    end

    to_unload.each { |nm| unload_level(nm) }
    true
  end

  def effective_mount_budget_usec : Int64
    base_ms = Math.max(0.5_f32, @mount_frame_budget_ms)
    if Godot::Bridge.init_done? && Godot::Engine.is_editor_hint
      return (Math.max(base_ms, 8.0_f32) * 1000.0_f32).to_i64
    end
    (base_ms * 1000.0_f32).to_i64
  end

  def slice_budget_exceeded? : Bool
    return false unless Godot::Bridge.init_done?
    return false if @slice_start_usec <= 0_i64
    (Godot::Time.get_ticks_usec - @slice_start_usec) >= effective_mount_budget_usec
  end

  def flush_pending_mounts! : Void
    {% if flag?(:wasm) || flag?(:web) || flag?(:android) %}
      @mounting_levels.values.to_a.each do |mnt|
        @slice_start_usec = 0_i64
        step_mounting_level!(mnt, ignore_budget: true)
      end
    {% else %}
      guard = 0
      while !@mounting_levels.empty? && guard < 4096
        @slice_start_usec = 0_i64
        Fiber.yield
        guard += 1
      end
    {% end %}
  end

  private def scatter_entity_node?(node : Godot::Node) : Bool
    SolvinTrenchbroom::Hooks.deferred_scatter_entity?(node)
  end

  private def immediate_shell_entity?(node : Godot::Node) : Bool
    return true unless node.alive?
    return true if node.is_a?(WorldSpawn) || node.is_a?(Illusion) || node.is_a?(PlayerSpawn)
    return false if node.pointer.null?
    Godot::Bridge.object_is_class(node.pointer, "WorldSpawn") ||
      Godot::Bridge.object_is_class(node.pointer, "Illusion") ||
      Godot::Bridge.object_is_class(node.pointer, "PlayerSpawn") ||
      Godot::Bridge.object_is_class(node.pointer, "Marker3D")
  end

  private def clear_owner_for_detach!(node : Godot::Node, level_root : Godot::Node) : Bool
    return false unless node.alive?
    owned = (node.get_owner.try(&.pointer) == level_root.pointer)
    node.children.each { |sub| clear_owner_for_detach!(sub, level_root) if sub.alive? }
    node.set_owner(nil) if owned
    owned
  end

  private def restore_owner_after_attach!(node : Godot::Node, level_root : Godot::Node) : Void
    return unless node.alive? && level_root.alive?
    node.set_owner(level_root)
    node.children.each do |sub|
      next unless sub.alive?
      nm = sub.get_name.to_s
      if nm == "Mesh" || nm == "TriggerShape" || nm.ends_with?("_collision_shape") || nm.ends_with?("_occluder_instance")
        sub.set_owner(level_root)
      end
    end
  end

  private def extract_deferred_level_entities!(
    level_inst : Godot::Node,
    mnt_caps_out : Array(Godot::Node)
  ) : Array(Tuple(Godot::Node, Godot::Node, Bool))
    primary_items = [] of Tuple(Godot::Node, Godot::Node, Bool)
    scatter_items = [] of Tuple(Godot::Node, Godot::Node, Bool)
    handler_items = [] of Tuple(Godot::Node, Godot::Node, Bool)

    level_inst.children.to_a.each do |top_ch|
      next unless top_ch.alive?
      top_name = top_ch.get_name.to_s
      if top_name == "Map" || (!top_ch.pointer.null? && top_ch.has_method("verify_and_build"))
        top_ch.children.to_a.each do |ent|
          next unless ent.alive?
          if immediate_shell_entity?(ent)
            mnt_caps_out << ent
            next
          end
          was_owned = clear_owner_for_detach!(ent, level_inst)
          top_ch.remove_child(ent)
          if scatter_entity_node?(ent)
            scatter_items << {top_ch, ent, was_owned}
          else
            primary_items << {top_ch, ent, was_owned}
          end
        end
      elsif top_ch.is_a?(RebuildHandler) || (!top_ch.pointer.null? && Godot::Bridge.object_is_class(top_ch.pointer, "RebuildHandler"))
        was_owned = clear_owner_for_detach!(top_ch, level_inst)
        level_inst.remove_child(top_ch)
        handler_items << {level_inst, top_ch, was_owned}
      else
        mnt_caps_out << top_ch
      end
    end

    primary_items.concat(scatter_items)
    primary_items.concat(handler_items)
    primary_items
  end

  private def step_mounting_level!(mnt : MountingLevel, ignore_budget : Bool = false) : Void
    begin
      while mnt.next_index < mnt.detached_items.size
        break if mnt.cancelled || !alive? || !mnt.level_inst.alive? || !mnt.level_inst.is_inside_tree
        parent_n, child_n, was_owned = mnt.detached_items[mnt.next_index]
        mnt.next_index += 1
        if child_n.alive?
          if parent_n.alive? && parent_n.is_inside_tree
            mnt.record_capabilities!(child_n)
            parent_n.add_child(child_n)
            if was_owned && mnt.level_inst.alive?
              restore_owner_after_attach!(child_n, mnt.level_inst)
            end
          else
            child_n.destroy unless child_n.pointer.null?
          end
        end

        if !ignore_budget && mnt.next_index < mnt.detached_items.size && slice_budget_exceeded?
          return
        end
      end

      if !mnt.cancelled && alive? && mnt.level_inst.alive? && mnt.level_inst.is_inside_tree
        mnt.level_inst.remove_meta("level_mounting_in_progress") if mnt.level_inst.has_meta("level_mounting_in_progress")
        @mounting_levels.delete(mnt.slug) if @mounting_levels[mnt.slug]?.same?(mnt)
        mark_level_loaded!(mnt.level_name, mounted_info: mnt)
      else
        mnt.destroy_remaining_detached!
        @mounting_levels.delete(mnt.slug) if @mounting_levels[mnt.slug]?.same?(mnt)
      end
    rescue ex
      Godot.printerr("[Areas] Error during cooperative mount of '#{mnt.level_name}': #{ex.message}")
      mnt.destroy_remaining_detached!
      @mounting_levels.delete(mnt.slug) if @mounting_levels[mnt.slug]?.same?(mnt)
    end
  end

  private def begin_staged_level_mount!(req : PendingLoad, inst : Godot::Node) : Void
    inst.set_meta("streamed_at_runtime", true)
    inst_name = inst.get_name.to_s
    if inst_name.empty? || MapLayerSplitter.normalize_slug(inst_name) != req.slug
      inst.set_name(req.level_name)
    end

    shell_nodes = [] of Godot::Node
    detached = extract_deferred_level_entities!(inst, shell_nodes)

    if detached.empty?
      if req.parent_node.alive?
        req.parent_node.add_child(inst)
      else
        add_child(inst)
      end
      mnt_imm = MountingLevel.new(req.level_name, req.slug, inst, detached)
      shell_nodes.each { |sn| mnt_imm.record_capabilities!(sn) }
      mark_level_loaded!(req.level_name, mounted_info: mnt_imm)
      return
    end

    inst.set_meta("level_mounting_in_progress", true)
    mnt = MountingLevel.new(req.level_name, req.slug, inst, detached)
    shell_nodes.each { |sn| mnt.record_capabilities!(sn) }
    if prev_mnt = @mounting_levels[req.slug]?
      prev_mnt.destroy_remaining_detached! unless prev_mnt.same?(mnt)
    end
    @mounting_levels[req.slug] = mnt

    if req.parent_node.alive?
      req.parent_node.add_child(inst)
    else
      add_child(inst)
    end

    {% if flag?(:wasm) || flag?(:web) || flag?(:android) %}
      step_mounting_level!(mnt)
    {% else %}
      spawn(name: "LevelMount:#{req.slug}") do
        begin
          while mnt.next_index < mnt.detached_items.size
            break if mnt.cancelled || !alive? || !mnt.level_inst.alive? || !mnt.level_inst.is_inside_tree
            parent_n, child_n, was_owned = mnt.detached_items[mnt.next_index]
            mnt.next_index += 1
            if child_n.alive?
              if parent_n.alive? && parent_n.is_inside_tree
                mnt.record_capabilities!(child_n)
                parent_n.add_child(child_n)
                if was_owned && mnt.level_inst.alive?
                  restore_owner_after_attach!(child_n, mnt.level_inst)
                end
              else
                child_n.destroy unless child_n.pointer.null?
              end
            end

            if mnt.next_index < mnt.detached_items.size && slice_budget_exceeded?
              Fiber.yield
            end
          end

          if !mnt.cancelled && alive? && mnt.level_inst.alive? && mnt.level_inst.is_inside_tree
            mnt.level_inst.remove_meta("level_mounting_in_progress") if mnt.level_inst.has_meta("level_mounting_in_progress")
            @mounting_levels.delete(mnt.slug) if @mounting_levels[mnt.slug]?.same?(mnt)
            mark_level_loaded!(mnt.level_name, mounted_info: mnt)
          else
            mnt.destroy_remaining_detached!
            @mounting_levels.delete(mnt.slug) if @mounting_levels[mnt.slug]?.same?(mnt)
          end
        rescue ex
          Godot.printerr("[Areas] Error during cooperative mount of '#{mnt.level_name}': #{ex.message}")
          mnt.destroy_remaining_detached!
          @mounting_levels.delete(mnt.slug) if @mounting_levels[mnt.slug]?.same?(mnt)
        end
      end
    {% end %}
  end

  def _process(delta : Float64) : Void
    @elapsed_time += delta
    @slice_start_usec = Godot::Bridge.init_done? ? Godot::Time.get_ticks_usec : 0_i64
    SolvinTrenchbroom::Hooks.notify_areas_process_tick!(self, delta)

    if !@mounting_levels.empty?
      {% if flag?(:wasm) || flag?(:web) || flag?(:android) %}
        @mounting_levels.values.to_a.each do |mnt|
          break if slice_budget_exceeded?
          step_mounting_level!(mnt)
        end
      {% else %}
        Fiber.yield
      {% end %}
    end

    if !@pending_loads.empty? && (@mounting_levels.empty? || !slice_budget_exceeded?)
      started_staged = [] of String
      completed_immediate = [] of PendingLoad

      @pending_loads.each do |key, req|
        next if (@elapsed_time - req.requested_at) < @simulated_load_delay.to_f64

        if req.use_threaded_loader
          raw_status = ResourceLoader.instance.call_i64("load_threaded_get_status", req.res_path)
          status = ResourceLoader::ThreadLoadStatus.from_value?(raw_status) || ResourceLoader::ThreadLoadStatus::ThreadLoadFailed
          case status
          when ResourceLoader::ThreadLoadStatus::ThreadLoadLoaded
            started_staged << key
            if res = ResourceLoader.load_threaded_get(req.res_path)
              if ps = res.godot_as?(PackedScene)
                if inst = ps.instantiate
                  begin_staged_level_mount!(req, inst)
                else
                  completed_immediate << req
                end
              else
                completed_immediate << req
              end
            else
              completed_immediate << req
            end
            break
          when ResourceLoader::ThreadLoadStatus::ThreadLoadFailed, ResourceLoader::ThreadLoadStatus::ThreadLoadInvalidResource
            completed_immediate << req
          end
        else
          lvl = Godot.create(Level)
          lvl.set_meta("streamed_at_runtime", true)
          lvl.set_name(req.level_name)
          if req.parent_node.alive?
            req.parent_node.add_child(lvl)
          else
            add_child(lvl)
          end
          completed_immediate << req
        end
      end

      started_staged.each { |k| @pending_loads.delete(k) }
      completed_immediate.each { |req| mark_level_loaded!(req.level_name) }
    end

    Expressions.tick_timers!(delta)
  end

  private def search_scope_root : Godot::Node
    if p = get_parent
      return p if p.alive? && SolvinTrenchbroom::Hooks.scene_scope_root?(p)
    end
    self
  end

  private def scan_existing_levels(root : Godot::Node) : Void
    return unless root.alive?
    root.children.each do |ch|
      next unless ch.alive?
      if ch.is_a?(Level)
        slug = MapLayerSplitter.normalize_slug(ch.get_name.to_s)
        key = slug.empty? ? ch.get_name.to_s : slug
        @loaded_levels.add(key)
        @node_backed_levels.add(key)
      end
      scan_existing_levels(ch) if ch.is_a?(Areas) || ch.is_a?(Level)
    end
  end

  private def find_level_node(root : Godot::Node, target_name : String) : Godot::Node?
    return nil unless root.alive?
    target_slug = MapLayerSplitter.normalize_slug(target_name)
    root.children.each do |ch|
      next unless ch.alive?
      ch_name = ch.get_name.to_s
      if ch_name == target_name || (!target_slug.empty? && (ch.is_a?(Level) || root.pointer == pointer) && MapLayerSplitter.normalize_slug(ch_name) == target_slug)
        return ch
      end
      if ch.is_a?(Areas) || ch.is_a?(Level)
        if found = find_level_node(ch, target_name)
          return found
        end
      end
    end
    nil
  end
end

@[Tool]
node AreaSeamGate < Area3D do
  @[Export]
  property target_level_name : String = "next_level"

  @[Export]
  property gate_size : Vector3 = Vector3.new(3.0_f32, 3.0_f32, 0.5_f32)

  @[ExportEnum(SeamBlockMode)]
  property block_mode : Int32 = SeamBlockMode::BOTH.value

  @[Export]
  property show_debug : Bool = true

  @[ExportGroup("Signal Expressions")]
  signal_expr on_blocked
  signal_expr on_unlocked

  @[Export]
  property facing_material : Material? = nil

  def facing_material : Material?
    if fm = @facing_material
      return fm if fm.alive?
    end
    @facing_material = Helpers.default_facing_material
  end

  @[Export]
  property func_godot_properties : Dictionary = Dictionary.new

  def func_godot_properties=(props : Dictionary)
    @func_godot_properties = props
    _func_godot_apply_properties(props) if alive?
  end

  @[Export]
  property attach_to : String = ""

  def attach_to=(val : String)
    @attach_to = val
    set_meta("attach_to", val) if alive?
  end

  signal seam_blocked(level_name : String)
  signal seam_unlocked(level_name : String)

  @is_blocking : Bool = false
  @blocked_player : Godot::Node3D? = nil
  @barrier_body : StaticBody3D? = nil
  @barrier_mesh : MeshInstance3D? = nil
  @loading_canvas : CanvasLayer? = nil
  @last_gate_size : Vector3 = Vector3::ZERO

  def initialize(pointer : Void* = Pointer(Void).null)
    super(pointer)
    if !pointer.null? && alive?
      if get_collision_layer == 1_u32 && get_collision_mask == 1_u32
        set_collision_layer(0_u32)
        set_collision_mask(2_u32)
      end
    end
  end

  private def resolve_scene_owner : Godot::Node?
    if is_inside_tree
      if tree = get_tree
        if !tree.pointer.null? && tree.alive? && Helpers.scene_authoring_mode?(self)
          if esr = tree.get_edited_scene_root
            if !esr.pointer.null? && esr.alive? && (esr.pointer == pointer || esr.is_ancestor_of(self))
              return esr
            end
          end
        end
      end
    end
    if ow = get_owner
      return ow if !ow.pointer.null? && ow.alive?
    end
    return self if has_meta("serialize_on_rebuild")
    nil
  end

  private def ensure_default_gate_layers! : Void
    return unless alive?
    props = Helpers.resolve_entity_properties(self, @func_godot_properties)
    has_custom_layer = props && props.has_key?("collision_layer") && !(props["collision_layer"].as_s rescue props["collision_layer"].to_s).strip.empty?
    has_custom_mask = props && props.has_key?("collision_mask") && !(props["collision_mask"].as_s rescue props["collision_mask"].to_s).strip.empty?
    if !has_custom_layer && !has_custom_mask && get_collision_layer == 1_u32 && get_collision_mask == 1_u32
      set_collision_layer(0_u32)
      set_collision_mask(2_u32)
    end
  end

  def _func_godot_apply_properties(entity_properties : Dictionary) : Void
    @func_godot_properties = entity_properties
    Helpers.apply_entity_name(self, entity_properties)
    if entity_properties.has_key?("target_level_name")
      s = entity_properties["target_level_name"].as_s rescue ""
      @target_level_name = s unless s.empty?
    elsif entity_properties.has_key?("level")
      s = entity_properties["level"].as_s rescue ""
      @target_level_name = s unless s.empty?
    end
    if entity_properties.has_key?("block_mode")
      mode_val = entity_properties["block_mode"]
      @block_mode = (mode_val.as_i64 rescue (mode_val.as_s.to_i64? || @block_mode.to_i64)).to_i32
    end
    if entity_properties.has_key?("show_debug")
      v = entity_properties["show_debug"]
      @show_debug = (v.as_bool rescue (v.as_i64 != 0 rescue true))
    end
    if entity_properties.has_key?("on_blocked")
      @on_blocked = (entity_properties["on_blocked"].as_s rescue "").strip
    end
    if entity_properties.has_key?("on_unlocked")
      @on_unlocked = (entity_properties["on_unlocked"].as_s rescue "").strip
    end
    @attach_to = Attachment.apply_property(self, entity_properties)
  end

  def on_map_build : Void
    _func_godot_build_complete
  end

  def _func_godot_build_complete : Void
    apply_brush_bounds!
    rebuild
  end

  def apply_brush_bounds! : Bool
    return false unless alive?
    if info = Helpers.get_facing_info(self, facing_material, allow_unfaced_fallback: true, fallback_facing_names: ["special/seam", "special/trigger", "special/marking_*"])
      if raw_mi = info.mesh_node
        if raw_mi.alive? && raw_mi.pointer != pointer
          remove_child(raw_mi)
          raw_mi.queue_free
          Helpers.clear_direct_collision_shapes(self)
          old_xf = get_transform
          new_origin = old_xf * info.local_center
          new_basis = (old_xf.basis * info.basis).orthonormalized
          set_transform(Transform3D.new(new_basis, new_origin))
        end
      end
      @gate_size = Vector3.new(Math.max(info.width, 0.25_f32), Math.max(info.height, 0.25_f32), Math.max(info.depth, 0.25_f32))
      return true
    end
    false
  end

  @[ExportToolButton("Rebuild Seam Gate")]
  def rebuild : Void
    return unless alive?
    ensure_default_gate_layers!
    apply_brush_bounds!
    ensure_gate_nodes
    Helpers.apply_common_entity_properties!(self)
    @last_gate_size = @gate_size
  end

  def _ready : Void
    rebuild
    if !Helpers.scene_authoring_mode?(self)
      body_entered.connect { |body| on_body_entered(body) }
      body_exited.connect { |body| on_body_exited(body) }
    end
  end

  def on_body_entered(body : Godot::Node3D) : Void
    return if Helpers.scene_authoring_mode?(self)
    return unless body.alive?
    if SolvinTrenchbroom::Hooks.is_player_node?(body)
      check_and_block_player(body)
    end
  end

  def on_body_exited(body : Godot::Node3D) : Void
    return if Engine.is_editor_hint
    return unless body.alive?
    if SolvinTrenchbroom::Hooks.is_player_node?(body)
      if @blocked_player.try(&.pointer) == body.pointer && !@is_blocking
        @blocked_player = nil
      end
    end
  end

  def check_and_block_player(player : Godot::Node3D? = nil) : Bool
    mgr = Areas.instance_or_find(self)
    loaded = mgr ? mgr.is_level_loaded?(@target_level_name) : false
    if loaded
      deactivate_block!
      return false
    end

    mgr.try(&.load_child_level(@target_level_name))
    @blocked_player = player if player
    activate_block!
    true
  end

  def activate_block! : Void
    return if @is_blocking
    @is_blocking = true
    ensure_gate_nodes

    mode = SeamBlockMode.from_value?(@block_mode) || SeamBlockMode::BOTH
    use_force_field = (mode == SeamBlockMode::FORCE_FIELD || mode == SeamBlockMode::BOTH)
    use_overlay = (mode == SeamBlockMode::LOADING_OVERLAY || mode == SeamBlockMode::BOTH)

    if use_force_field
      if body = @barrier_body
        Helpers.turn_on(body) if body.alive?
      end
      if mi = @barrier_mesh
        mi.set_visible(true) if mi.alive?
      end
    end

    if use_overlay
      SolvinTrenchbroom::Hooks.set_player_loading_blocked!(@blocked_player, true)
      show_loading_overlay(true)
    end

    run_on_blocked(@blocked_player, @target_level_name)
    emit(seam_blocked, @target_level_name)
  end

  def deactivate_block! : Void
    return unless @is_blocking
    @is_blocking = false

    if body = @barrier_body
      Helpers.turn_off(body) if body.alive?
    end
    if mi = @barrier_mesh
      mi.set_visible(false) if mi.alive?
    end
    SolvinTrenchbroom::Hooks.set_player_loading_blocked!(@blocked_player, false)
    show_loading_overlay(false)
    run_on_unlocked(@blocked_player, @target_level_name)
    emit(seam_unlocked, @target_level_name)
  end

  def blocking? : Bool
    @is_blocking
  end

  def _process(_delta : Float64) : Void
    rebuild if Engine.is_editor_hint && @gate_size != @last_gate_size

    if @is_blocking
      if mgr = Areas.instance_or_find(self)
        deactivate_block! if mgr.is_level_loaded?(@target_level_name)
      end
    end

    if @show_debug && Diorite::DebugDrawManager.active_count > 0 && (Engine.is_editor_hint || @is_blocking)
      col = @is_blocking ? SolvinTrenchbroom::DebugColors::RED : SolvinTrenchbroom::DebugColors::LIGHT_BLUE
      DebugDraw.obb_3d(global_position, @gate_size, global_basis, col)
      label_pos = global_position + Vector3.new(0.0_f32, @gate_size.y * 0.5_f32 + 0.25_f32, 0.0_f32)
      status_txt = @is_blocking ? "SEAM LOCKED: #{@target_level_name}" : "SeamGate -> #{@target_level_name}"
      DebugDraw.text_3d(label_pos, status_txt, col)
    end
  end

  private def ensure_gate_nodes : Void
    ow = resolve_scene_owner
    trig_cs = get_node_or_null("GateTriggerShape").try(&.godot_as?(CollisionShape3D))
    if !trig_cs
      trig_cs = Godot.create(CollisionShape3D)
      trig_cs.set_name("GateTriggerShape")
      add_child(trig_cs)
    end
    Helpers.set_owner_if_in_editor(trig_cs, ow)
    box = trig_cs.get_shape.try(&.godot_as?(BoxShape3D)) || Godot.create(BoxShape3D)
    box.set_size(Vector3.new(@gate_size.x, @gate_size.y, Math.max(@gate_size.z, 1.0_f32)))
    trig_cs.set_shape(box)

    body = get_node_or_null("ForceFieldBody").try(&.godot_as?(StaticBody3D))
    if !body
      body = Godot.create(StaticBody3D)
      body.set_name("ForceFieldBody")
      add_child(body)
    end
    Helpers.set_owner_if_in_editor(body, ow)
    @barrier_body = body

    wall_cs = body.get_node_or_null("WallShape").try(&.godot_as?(CollisionShape3D))
    if !wall_cs
      wall_cs = Godot.create(CollisionShape3D)
      wall_cs.set_name("WallShape")
      body.add_child(wall_cs)
    end
    Helpers.set_owner_if_in_editor(wall_cs, ow)
    wall_box = wall_cs.get_shape.try(&.godot_as?(BoxShape3D)) || Godot.create(BoxShape3D)
    wall_box.set_size(@gate_size)
    wall_cs.set_shape(wall_box)

    mi = get_node_or_null("ForceFieldMesh").try(&.godot_as?(MeshInstance3D))
    if !mi
      mi = Godot.create(MeshInstance3D)
      mi.set_name("ForceFieldMesh")
      add_child(mi)
    end
    Helpers.set_owner_if_in_editor(mi, ow)
    @barrier_mesh = mi
    bm = Godot.create(BoxMesh)
    bm.set_size(Vector3.new(@gate_size.x, @gate_size.y, 0.06_f32))
    mi.set_mesh(bm)
    mi.set_material_override(SolvinTrenchbroom::Hooks.build_seam_force_field_material(self))

    if !@is_blocking
      Helpers.turn_off(body)
      mi.set_visible(false)
    end
  end

  private def show_loading_overlay(visible_state : Bool) : Void
    if !visible_state
      if canvas = @loading_canvas
        if canvas.alive?
          remove_child(canvas)
          canvas.queue_free
        end
        @loading_canvas = nil
      end
      return
    end

    return if @loading_canvas.try(&.alive?)

    canvas = Godot.create(CanvasLayer)
    canvas.set_name("SeamLoadingOverlay")
    canvas.set_layer(100_i64)

    bg = Godot.create(ColorRect)
    bg.set_name("DimBackground")
    bg.set_anchors_preset(Control::LayoutPreset::PresetFullRect, false)
    mid = SolvinTrenchbroom::DebugColors::MIDNIGHT
    bg.set_color(Color.new(mid.r, mid.g, mid.b, 0.88_f32))
    canvas.add_child(bg)

    label = Godot.create(Label)
    label.set_name("LoadingLabel")
    label.set_anchors_preset(Control::LayoutPreset::PresetCenter, false)
    label.set_text("LOADING AREA: #{@target_level_name.upcase}...")
    label.set_horizontal_alignment(1)
    canvas.add_child(label)

    add_child(canvas)
    @loading_canvas = canvas
  end
end
