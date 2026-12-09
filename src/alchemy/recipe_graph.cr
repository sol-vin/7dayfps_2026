# ==============================================================================
# Sequential Multi-Shake Potion Recipe Flowchart Data Model & Evaluator
# ==============================================================================
# Supports gated multi-shake alchemy where each shake evaluates the multiset of
# active ingredients currently inside the Potion Orb (`current_substance_id` +
# `pending_ingredients`):
#   - `Greenleaf -> Shake`                     == `Basic Salve`
#   - `Basic Salve + Greenleaf -> Shake`       == `Concentrated Salve`
#   - `Greenleaf + Greenleaf -> Shake`         == `Greenleaf Paste`
#   - `Redshroom + Redshroom -> Shake`         == `Redshroom Paste`
#   - `Demonweed + Demonweed -> Shake`         == `EXPLODE`
#   - Any unmatched combination when shaken    == `Failed Brew` (`failed_brew`)

module Alchemy
  DEFAULT_RECIPES_PATH = "res://resources/master_recipes.tres"

  enum ReactionKind : Int64
    None    = 0
    Explode = 1
  end

  enum MixOutcomeKind : Int64
    NoOp           = 0
    Substance      = 1
    AnonymousStage = 2
    Reaction       = 3
    Failed         = 4
  end

  struct MixOutcome
    getter kind : MixOutcomeKind
    getter substance_id : String
    getter reaction : ReactionKind

    def initialize(
      @kind : MixOutcomeKind,
      @substance_id : String = "",
      @reaction : ReactionKind = ReactionKind::None,
    )
    end

    def self.no_op(current_id : String? = nil) : MixOutcome
      new(MixOutcomeKind::NoOp, current_id || "")
    end

    def self.substance(id : String) : MixOutcome
      new(MixOutcomeKind::Substance, id.strip.downcase)
    end

    def self.anonymous_stage(stage_token : String) : MixOutcome
      new(MixOutcomeKind::AnonymousStage, stage_token)
    end

    def self.reaction(kind : ReactionKind) : MixOutcome
      new(MixOutcomeKind::Reaction, "", kind)
    end

    def self.failed(failed_id : String = "failed_brew") : MixOutcome
      clean = failed_id.strip.downcase
      new(MixOutcomeKind::Failed, clean.empty? ? "failed_brew" : clean)
    end

    def explodes? : Bool
      @kind == MixOutcomeKind::Reaction && @reaction == ReactionKind::Explode
    end

    def failed? : Bool
      @kind == MixOutcomeKind::Failed
    end

    def produces_substance? : Bool
      @kind == MixOutcomeKind::Substance || @kind == MixOutcomeKind::AnonymousStage || @kind == MixOutcomeKind::Failed
    end
  end

  struct RecipeNodeSpec
    property id : String
    property kind : String # "ingredient" | "mix" | "explode"
    property ingredient_id : String
    property position : Godot::Vector2
    property input_count : Int32

    def initialize(
      @id : String,
      @kind : String,
      @ingredient_id : String = "",
      @position : Godot::Vector2 = Godot::Vector2.zero,
      @input_count : Int32 = 2,
    )
    end
  end

  struct RecipeEdgeSpec
    property from_node : String
    property from_port : Int32
    property to_node : String
    property to_port : Int32

    def initialize(
      @from_node : String,
      @from_port : Int32,
      @to_node : String,
      @to_port : Int32,
    )
    end
  end

  def self.canonical_mix_signature(tokens : ::Array(String)) : String
    cleaned = tokens.compact_map do |t|
      s = t.strip.downcase
      s.empty? ? nil : s
    end
    cleaned.sort!.join("+")
  end

  # Pure-Crystal starter flowchart matching the exact approved recipes:
  #   1. Greenleaf -> MIX -> Basic Salve
  #   2. Basic Salve + Greenleaf -> MIX -> Concentrated Salve
  #   3. Greenleaf + Greenleaf -> MIX -> Greenleaf Paste
  #   4. Redshroom + Redshroom -> MIX -> Redshroom Paste
  #   5. Demonweed + Demonweed -> MIX -> EXPLODE
  #   6. Redshroom Paste + Demonweed -> MIX -> (+ Demonweed) -> MIX -> Bombshine
  def self.starter_recipe_graph : Tuple(::Array(RecipeNodeSpec), ::Array(RecipeEdgeSpec))
    nodes = [
      # Row 1: Greenleaf -> MIX -> Basic Salve -> (+ Greenleaf) -> MIX -> Concentrated Salve -> (+ Greenleaf Paste) -> MIX -> Super Concentrated Salve
      RecipeNodeSpec.new("ing_greenleaf_1", "ingredient", "greenleaf", Godot::Vector2.new(60.0_f32, 60.0_f32)),
      RecipeNodeSpec.new("mix_basic_salve", "mix", "", Godot::Vector2.new(320.0_f32, 60.0_f32), 2),
      RecipeNodeSpec.new("ing_basic_salve", "ingredient", "basic_salve", Godot::Vector2.new(580.0_f32, 60.0_f32)),
      RecipeNodeSpec.new("ing_greenleaf_2", "ingredient", "greenleaf", Godot::Vector2.new(580.0_f32, 200.0_f32)),
      RecipeNodeSpec.new("mix_conc_salve", "mix", "", Godot::Vector2.new(860.0_f32, 110.0_f32), 3),
      RecipeNodeSpec.new("ing_conc_salve", "ingredient", "concentrated_salve", Godot::Vector2.new(1120.0_f32, 110.0_f32)),
      RecipeNodeSpec.new("ing_greenleaf_paste_super", "ingredient", "greenleaf_paste", Godot::Vector2.new(1120.0_f32, 240.0_f32)),
      RecipeNodeSpec.new("mix_super_conc_salve", "mix", "", Godot::Vector2.new(1400.0_f32, 110.0_f32), 3),
      RecipeNodeSpec.new("ing_super_conc_salve", "ingredient", "super_concetrated_salve", Godot::Vector2.new(1660.0_f32, 110.0_f32)),

      # Row 2: Greenleaf + Greenleaf -> MIX -> Greenleaf Paste
      RecipeNodeSpec.new("ing_greenleaf_paste_src", "ingredient", "greenleaf", Godot::Vector2.new(60.0_f32, 320.0_f32)),
      RecipeNodeSpec.new("mix_greenleaf_paste", "mix", "", Godot::Vector2.new(320.0_f32, 320.0_f32), 3),
      RecipeNodeSpec.new("ing_greenleaf_paste_out", "ingredient", "greenleaf_paste", Godot::Vector2.new(580.0_f32, 320.0_f32)),

      # Row 3: Redshroom + Redshroom -> MIX -> Redshroom Paste -> (+ Demonweed) -> MIX -> (+ Demonweed) -> MIX -> Bombshine
      RecipeNodeSpec.new("ing_redshroom_src", "ingredient", "redshroom", Godot::Vector2.new(60.0_f32, 500.0_f32)),
      RecipeNodeSpec.new("mix_redshroom_paste", "mix", "", Godot::Vector2.new(320.0_f32, 500.0_f32), 3),
      RecipeNodeSpec.new("ing_redshroom_paste_out", "ingredient", "redshroom_paste", Godot::Vector2.new(580.0_f32, 500.0_f32)),
      RecipeNodeSpec.new("ing_demonweed_bomb_1", "ingredient", "demonweed", Godot::Vector2.new(580.0_f32, 610.0_f32)),
      RecipeNodeSpec.new("mix_bombshine_stage", "mix", "", Godot::Vector2.new(860.0_f32, 530.0_f32), 3),
      RecipeNodeSpec.new("ing_demonweed_bomb_2", "ingredient", "demonweed", Godot::Vector2.new(860.0_f32, 660.0_f32)),
      RecipeNodeSpec.new("mix_bombshine", "mix", "", Godot::Vector2.new(1140.0_f32, 560.0_f32), 3),
      RecipeNodeSpec.new("ing_bombshine_out", "ingredient", "bombshine", Godot::Vector2.new(1400.0_f32, 560.0_f32)),

      # Row 4: Demonweed + Demonweed -> MIX -> EXPLODE
      RecipeNodeSpec.new("ing_demonweed_src", "ingredient", "demonweed", Godot::Vector2.new(60.0_f32, 760.0_f32)),
      RecipeNodeSpec.new("mix_demonweed_explode", "mix", "", Godot::Vector2.new(320.0_f32, 760.0_f32), 3),
      RecipeNodeSpec.new("react_explode_1", "explode", "", Godot::Vector2.new(580.0_f32, 760.0_f32)),
    ]

    edges = [
      # 1. Greenleaf -> MIX -> Basic Salve
      RecipeEdgeSpec.new("ing_greenleaf_1", 0, "mix_basic_salve", 0),
      RecipeEdgeSpec.new("mix_basic_salve", 0, "ing_basic_salve", 0),

      # 2. Basic Salve + Greenleaf -> MIX -> Concentrated Salve -> (+ Greenleaf Paste) -> MIX -> Super Concentrated Salve
      RecipeEdgeSpec.new("ing_basic_salve", 0, "mix_conc_salve", 0),
      RecipeEdgeSpec.new("ing_greenleaf_2", 0, "mix_conc_salve", 1),
      RecipeEdgeSpec.new("mix_conc_salve", 0, "ing_conc_salve", 0),
      RecipeEdgeSpec.new("ing_conc_salve", 0, "mix_super_conc_salve", 0),
      RecipeEdgeSpec.new("ing_greenleaf_paste_super", 0, "mix_super_conc_salve", 1),
      RecipeEdgeSpec.new("mix_super_conc_salve", 0, "ing_super_conc_salve", 0),

      # 3. Greenleaf + Greenleaf -> MIX -> Greenleaf Paste
      RecipeEdgeSpec.new("ing_greenleaf_paste_src", 0, "mix_greenleaf_paste", 0),
      RecipeEdgeSpec.new("ing_greenleaf_paste_src", 0, "mix_greenleaf_paste", 1),
      RecipeEdgeSpec.new("mix_greenleaf_paste", 0, "ing_greenleaf_paste_out", 0),

      # 4. Redshroom + Redshroom -> MIX -> Redshroom Paste
      RecipeEdgeSpec.new("ing_redshroom_src", 0, "mix_redshroom_paste", 0),
      RecipeEdgeSpec.new("ing_redshroom_src", 0, "mix_redshroom_paste", 1),
      RecipeEdgeSpec.new("mix_redshroom_paste", 0, "ing_redshroom_paste_out", 0),

      # 5. Demonweed + Demonweed -> MIX -> EXPLODE
      RecipeEdgeSpec.new("ing_demonweed_src", 0, "mix_demonweed_explode", 0),
      RecipeEdgeSpec.new("ing_demonweed_src", 0, "mix_demonweed_explode", 1),
      RecipeEdgeSpec.new("mix_demonweed_explode", 0, "react_explode_1", 0),

      # 6. Redshroom Paste + Demonweed -> MIX -> (+ Demonweed) -> MIX -> Bombshine
      RecipeEdgeSpec.new("ing_redshroom_paste_out", 0, "mix_bombshine_stage", 0),
      RecipeEdgeSpec.new("ing_demonweed_bomb_1", 0, "mix_bombshine_stage", 1),
      RecipeEdgeSpec.new("mix_bombshine_stage", 0, "mix_bombshine", 0),
      RecipeEdgeSpec.new("ing_demonweed_bomb_2", 0, "mix_bombshine", 1),
      RecipeEdgeSpec.new("mix_bombshine", 0, "ing_bombshine_out", 0),
    ]

    {nodes, edges}
  end
end

@[Tool]
resource RecipeBook < Resource do
  @[Export]
  property nodes_data : ::Array(Godot::Dictionary) = [] of Godot::Dictionary

  @[Export]
  property connections_data : ::Array(Godot::Dictionary) = [] of Godot::Dictionary

  @[Export]
  property next_node_serial : Int32 = 100

  @nodes_cache : ::Array(Alchemy::RecipeNodeSpec) = [] of Alchemy::RecipeNodeSpec
  @edges_cache : ::Array(Alchemy::RecipeEdgeSpec) = [] of Alchemy::RecipeEdgeSpec
  @compiled_rules : Hash(String, Alchemy::MixOutcome) = Hash(String, Alchemy::MixOutcome).new
  @dirty : Bool = true

  def nodes_data=(val : ::Array(Godot::Dictionary))
    @nodes_data = val
    @dirty = true
    sync_spec_caches_from_dicts!
  end

  def connections_data=(val : ::Array(Godot::Dictionary))
    @connections_data = val
    @dirty = true
    sync_spec_caches_from_dicts!
  end

  def graph_nodes : ::Array(Alchemy::RecipeNodeSpec)
    sync_spec_caches_from_dicts! if @nodes_cache.empty? && !@nodes_data.empty?
    @nodes_cache
  end

  def graph_edges : ::Array(Alchemy::RecipeEdgeSpec)
    sync_spec_caches_from_dicts! if @edges_cache.empty? && !@connections_data.empty?
    @edges_cache
  end

  def set_graph!(
    nodes : ::Array(Alchemy::RecipeNodeSpec),
    edges : ::Array(Alchemy::RecipeEdgeSpec),
  ) : self
    @nodes_cache = nodes.dup
    @edges_cache = edges.dup
    @dirty = true

    if Godot::Bridge.init_done?
      nd_arr = [] of Godot::Dictionary
      nodes.each do |n|
        d = Godot::Dictionary.new
        d["id"] = n.id
        d["kind"] = n.kind
        d["ingredient_id"] = n.ingredient_id
        d["pos_x"] = n.position.x.to_f64
        d["pos_y"] = n.position.y.to_f64
        d["input_count"] = n.input_count.to_i64
        nd_arr << d
      end
      @nodes_data = nd_arr

      ed_arr = [] of Godot::Dictionary
      edges.each do |e|
        d = Godot::Dictionary.new
        d["from_node"] = e.from_node
        d["from_port"] = e.from_port.to_i64
        d["to_node"] = e.to_node
        d["to_port"] = e.to_port.to_i64
        ed_arr << d
      end
      @connections_data = ed_arr
    end

    compile_rules!
    self
  end

  def populate_defaults : Void
    populate_starter_defaults!
  end

  def populate_starter_defaults! : self
    nodes, edges = Alchemy.starter_recipe_graph
    set_graph!(nodes, edges)
  end

  def ensure_defaults_if_empty! : self
    if @nodes_cache.empty? && @nodes_data.empty?
      populate_starter_defaults!
    elsif @dirty
      sync_spec_caches_from_dicts! unless @nodes_data.empty? && !@nodes_cache.empty?
      compile_rules!
    end
    self
  end

  def allocate_node_id(prefix : String) : String
    @next_node_serial += 1
    "#{prefix}_#{@next_node_serial}"
  end

  private def sync_spec_caches_from_dicts! : Void
    return unless Godot::Bridge.init_done?
    return if @nodes_data.empty? && @connections_data.empty?

    parsed_nodes = [] of Alchemy::RecipeNodeSpec
    @nodes_data.each do |d|
      nid = d.has_key?("id") ? (d["id"].as_s rescue "").strip : ""
      next if nid.empty?
      kind = d.has_key?("kind") ? (d["kind"].as_s rescue "ingredient").strip.downcase : "ingredient"
      ing_id = d.has_key?("ingredient_id") ? (d["ingredient_id"].as_s rescue "").strip.downcase : ""
      px = d.has_key?("pos_x") ? (d["pos_x"].as_f64.to_f32 rescue 0.0_f32) : 0.0_f32
      py = d.has_key?("pos_y") ? (d["pos_y"].as_f64.to_f32 rescue 0.0_f32) : 0.0_f32
      in_cnt = d.has_key?("input_count") ? (d["input_count"].as_i64.to_i32 rescue 2) : 2
      parsed_nodes << Alchemy::RecipeNodeSpec.new(nid, kind, ing_id, Godot::Vector2.new(px, py), Math.max(in_cnt, 2))
    end

    parsed_edges = [] of Alchemy::RecipeEdgeSpec
    @connections_data.each do |d|
      fn = d.has_key?("from_node") ? (d["from_node"].as_s rescue "").strip : ""
      tn = d.has_key?("to_node") ? (d["to_node"].as_s rescue "").strip : ""
      next if fn.empty? || tn.empty?
      fp = d.has_key?("from_port") ? (d["from_port"].as_i64.to_i32 rescue 0) : 0
      tp = d.has_key?("to_port") ? (d["to_port"].as_i64.to_i32 rescue 0) : 0
      parsed_edges << Alchemy::RecipeEdgeSpec.new(fn, fp, tn, tp)
    end

    @nodes_cache = parsed_nodes
    @edges_cache = parsed_edges
    @dirty = true
  end

  def compile_rules! : Hash(String, Alchemy::MixOutcome)
    sync_spec_caches_from_dicts! if @nodes_cache.empty? && !@nodes_data.empty?

    node_by_id = Hash(String, Alchemy::RecipeNodeSpec).new
    @nodes_cache.each { |n| node_by_id[n.id] = n }

    incoming_by_target = Hash(String, ::Array(Alchemy::RecipeEdgeSpec)).new
    outgoing_by_source = Hash(String, ::Array(Alchemy::RecipeEdgeSpec)).new

    @edges_cache.each do |e|
      next unless node_by_id.has_key?(e.from_node) && node_by_id.has_key?(e.to_node)
      (incoming_by_target[e.to_node] ||= [] of Alchemy::RecipeEdgeSpec) << e
      (outgoing_by_source[e.from_node] ||= [] of Alchemy::RecipeEdgeSpec) << e
    end

    rules = Hash(String, Alchemy::MixOutcome).new

    @nodes_cache.each do |node|
      next unless node.kind == "mix"
      in_edges = incoming_by_target[node.id]?
      next if in_edges.nil? || in_edges.empty?

      # Deduplicate at most one incoming wire per `to_port` on this MIX node
      seen_ports = Set(Int32).new
      input_tokens = [] of String

      in_edges.sort_by(&.to_port).each do |edge|
        next unless seen_ports.add?(edge.to_port)
        src = node_by_id[edge.from_node]?
        next unless src
        case src.kind
        when "ingredient"
          tok = src.ingredient_id.strip.downcase
          input_tokens << tok unless tok.empty?
        when "mix"
          # If MIX_A feeds into an Ingredient node AND also wires out, prefer the named substance
          named_tok : String? = nil
          if src_outs = outgoing_by_source[src.id]?
            src_outs.each do |so|
              if (tgt = node_by_id[so.to_node]?) && tgt.kind == "ingredient" && !tgt.ingredient_id.strip.empty?
                named_tok = tgt.ingredient_id.strip.downcase
                break
              end
            end
          end
          input_tokens << (named_tok || "__mix:#{src.id.downcase}")
        end
      end

      next if input_tokens.empty?

      # Resolve the MIX node's output target
      out_edges = outgoing_by_source[node.id]?
      next if out_edges.nil? || out_edges.empty?

      outcome : Alchemy::MixOutcome? = nil
      out_edges.each do |oe|
        tgt = node_by_id[oe.to_node]?
        next unless tgt
        case tgt.kind
        when "explode"
          outcome = Alchemy::MixOutcome.reaction(Alchemy::ReactionKind::Explode)
          break
        when "ingredient"
          tid = tgt.ingredient_id.strip.downcase
          unless tid.empty?
            outcome = Alchemy::MixOutcome.substance(tid)
            break
          end
        when "mix"
          outcome ||= Alchemy::MixOutcome.anonymous_stage("__mix:#{node.id.downcase}")
        end
      end

      if resolved = outcome
        sig = Alchemy.canonical_mix_signature(input_tokens)
        rules[sig] = resolved unless sig.empty?
      end
    end

    @compiled_rules = rules
    @dirty = false
    rules
  end

  # Returns `true` when `ingredient_id` is produced as the named output of at least
  # one MIX rule in this `RecipeBook`.
  def produces_substance_id?(ingredient_id : String) : Bool
    clean = ingredient_id.strip.downcase
    return false if clean.empty?
    compile_rules! if @dirty
    @compiled_rules.each_value do |outcome|
      if outcome.kind == Alchemy::MixOutcomeKind::Substance && outcome.substance_id == clean
        return true
      end
    end
    false
  end

  # Evaluates a completed shake on the Potion Orb:
  # - `current_substance_id`: existing potion/stage token in the orb (`nil` or `""` when empty)
  # - `pending_ingredients`: ingredients fed into the orb since the last completed shake
  def evaluate_mix(
    current_substance_id : String?,
    pending_ingredients : ::Array(String),
    failed_id : String = "failed_brew",
  ) : Alchemy::MixOutcome
    compile_rules! if @dirty

    active_pending = pending_ingredients.compact_map do |item|
      s = item.strip.downcase
      s.empty? ? nil : s
    end

    cur = current_substance_id.try(&.strip.downcase) || ""

    # Shaking when no new ingredients were added is a pure physical slosh no-op
    if active_pending.empty?
      return Alchemy::MixOutcome.no_op(cur.empty? ? nil : cur)
    end

    tokens = [] of String
    tokens << cur unless cur.empty?
    tokens.concat(active_pending)

    sig = Alchemy.canonical_mix_signature(tokens)
    if matched = @compiled_rules[sig]?
      matched
    else
      Alchemy::MixOutcome.failed(failed_id)
    end
  end

  @@cached_master : RecipeBook? = nil
  @@master_hook_registered : Bool = false

  protected def self.register_master_cleanup! : Void
    return if @@master_hook_registered
    @@master_hook_registered = true
    Godot::Bridge.register_shutdown_callback do
      @@cached_master = nil
    end
  end

  def self.load_master(reload : Bool = false) : RecipeBook
    if Godot::Bridge.init_done?
      register_master_cleanup!
      if !reload && (cached = @@cached_master) && !cached.pointer.null? && cached.alive?
        return cached
      end
      if Godot::ResourceLoader.exists(Alchemy::DEFAULT_RECIPES_PATH)
        cache_mode = reload ? Godot::ResourceLoader::CacheMode::CacheModeReplace : Godot::ResourceLoader::CacheMode::CacheModeReuse
        res = Godot::ResourceLoader.load(Alchemy::DEFAULT_RECIPES_PATH, "", cache_mode)
        if !res.pointer.null?
          if typed = Godot::Bridge.find_alive_instance(res.pointer).as?(RecipeBook)
            typed.ensure_defaults_if_empty!
            @@cached_master = typed
            return typed
          end
        end
      end
      inst = RecipeBook.create
      inst.populate_starter_defaults!
      @@cached_master = inst
      inst
    else
      inst = RecipeBook.new
      inst.populate_starter_defaults!
      inst
    end
  end
end
