# ==============================================================================
# Master Plant & Seed Registry (`PlantDef`, `PlantSpec`, `PlantList`)
# ==============================================================================
# Inspector-editable registry (`res://resources/master_plants.tres`) mirroring
# `IngredientList`. Defines plant species, their non-ingredient seeds, 2-minute
# vine growth duration (`vine0 -> vine1 -> vine2`), tangent-vine yield ingredient
# & count (`Greenleaf x4`, `Honeyfrond x2`, `Mandrake x1`, `Demonweed x1`),
# perennial regrowth vs single-harvest destruction, and TrenchBroom `seed_*`
# FGD point-entity synchronization.

module Alchemy
  DEFAULT_PLANTS_PATH = "res://resources/master_plants.tres"
  PLANTS_TEX_DIR      = "res://textures/plants"
  VINE_STAGE_0_PATH   = "res://textures/plants/vine0.png"
  VINE_STAGE_1_PATH   = "res://textures/plants/vine1.png"
  VINE_STAGE_2_PATH   = "res://textures/plants/vine2.png"

  DEFAULT_PLANT_GROW_SEC = 120.0_f32 # 2 minutes

  # Resolves convention seed sprite paths across `textures/plants/`,
  # `textures/seeds/`, `textures/ingredients/`, and `textures/`.
  def self.default_seed_texture_path_for(seed_id : String) : String?
    clean = normalize_ingredient_id(seed_id)
    return nil if clean.empty?

    candidates = {
      "#{PLANTS_TEX_DIR}/#{clean}.png",
      "res://textures/seeds/#{clean}.png",
      "#{INGREDIENTS_TEX_DIR}/#{clean}.png",
      "res://textures/#{clean}.png",
    }
    if Godot::Bridge.init_done?
      candidates.each do |candidate|
        return candidate if Godot::ResourceLoader.exists(candidate) || Godot::FileAccess.file_exists(candidate)
      end
    else
      candidates.each do |candidate|
        disk_rel = candidate.lchop("res://")
        return candidate if File.exists?(disk_rel)
      end
    end
    nil
  end

  def self.load_default_seed_texture_for(seed_id : String) : Godot::Texture2D?
    if path = default_seed_texture_path_for(seed_id)
      return load_texture_safe(path)
    end
    nil
  end

  def self.vine_texture_path_for_stage(stage : Int32) : String
    case stage.clamp(0, 2)
    when 0 then VINE_STAGE_0_PATH
    when 1 then VINE_STAGE_1_PATH
    else        VINE_STAGE_2_PATH
    end
  end

  def self.load_default_vine_texture(stage : Int32) : Godot::Texture2D?
    load_texture_safe(vine_texture_path_for_stage(stage))
  end

  # Pure-Crystal value mirror of a `PlantDef` usable in both Godot runtime and
  # headless unit specs without requiring live `RefCounted` allocation.
  struct PlantSpec
    property id : String
    property display_name : String
    property seed_id : String
    property seed_display_name : String
    property description : String
    property yield_ingredient_id : String
    property yield_count : Int32
    property grow_duration_sec : Float32
    property regrows_after_harvest : Bool
    property seed_color : Godot::Color
    property seed_world_size : Float32
    property generate_seed_fgd_entity : Bool

    def initialize(
      @id : String,
      @display_name : String,
      @seed_id : String,
      @seed_display_name : String,
      @yield_ingredient_id : String,
      @yield_count : Int32 = 1,
      @grow_duration_sec : Float32 = DEFAULT_PLANT_GROW_SEC,
      @regrows_after_harvest : Bool = true,
      @seed_color : Godot::Color = Godot::Color.new(0.46_f32, 0.78_f32, 0.28_f32, 1.0_f32),
      @seed_world_size : Float32 = 0.30_f32,
      @generate_seed_fgd_entity : Bool = true,
      @description : String = "",
    )
    end

    def single_harvest_destroyed? : Bool
      !@regrows_after_harvest
    end
  end

  # Canonical plant registry specs:
  # - Greenleaf Plant (`greenleaf_seed`) -> x4 `greenleaf`, regrows over 2 minutes
  # - Honeyfrond Plant (`honeyfrond_seed`) -> x2 `honeyfrond`, regrows over 2 minutes
  # - Mandrake Plant (`babydrake`) -> x1 `mandrake`, destroyed when harvested
  # - Demonweed Plant (`demonseed`) -> x1 `demonweed`, destroyed when harvested
  def self.starter_plant_specs : ::Array(PlantSpec)
    [
      PlantSpec.new(
        id: "greenleaf_plant",
        display_name: "Greenleaf Plant",
        seed_id: "greenleaf_seed",
        seed_display_name: "Greenleaf Seed",
        yield_ingredient_id: "greenleaf",
        yield_count: 4,
        grow_duration_sec: DEFAULT_PLANT_GROW_SEC,
        regrows_after_harvest: true,
        seed_color: Godot::Color.new(0.58_f32, 0.88_f32, 0.22_f32, 1.0_f32),
        seed_world_size: 0.30_f32,
        generate_seed_fgd_entity: true,
        description: "Hardy alchemical vine yielding 4 Greenleafs. Regrows after all leaves are picked."
      ),
      PlantSpec.new(
        id: "honeyfrond_plant",
        display_name: "Honeyfrond Plant",
        seed_id: "honeyfrond_seed",
        seed_display_name: "Honeyfrond Seed",
        yield_ingredient_id: "honeyfrond",
        yield_count: 2,
        grow_duration_sec: DEFAULT_PLANT_GROW_SEC,
        regrows_after_harvest: true,
        seed_color: Godot::Color.new(0.84_f32, 0.59_f32, 0.19_f32, 1.0_f32),
        seed_world_size: 0.30_f32,
        generate_seed_fgd_entity: true,
        description: "Resin-bearing vine yielding 2 Honeyfronds. Regrows after both fronds are picked."
      ),
      PlantSpec.new(
        id: "mandrake_plant",
        display_name: "Mandrake Plant",
        seed_id: "babydrake",
        seed_display_name: "Babydrake",
        yield_ingredient_id: "mandrake",
        yield_count: 1,
        grow_duration_sec: DEFAULT_PLANT_GROW_SEC,
        regrows_after_harvest: false,
        seed_color: Godot::Color.new(0.73_f32, 0.36_f32, 0.16_f32, 1.0_f32),
        seed_world_size: 0.32_f32,
        generate_seed_fgd_entity: true,
        description: "Grows a single mature Mandrake from a Babydrake. Uprooting the Mandrake destroys the plant."
      ),
      PlantSpec.new(
        id: "demonweed_plant",
        display_name: "Demonweed Plant",
        seed_id: "demonseed",
        seed_display_name: "Demonseed",
        yield_ingredient_id: "demonweed",
        yield_count: 1,
        grow_duration_sec: DEFAULT_PLANT_GROW_SEC,
        regrows_after_harvest: false,
        seed_color: Godot::Color.new(0.92_f32, 0.20_f32, 0.18_f32, 1.0_f32),
        seed_world_size: 0.30_f32,
        generate_seed_fgd_entity: true,
        description: "Volatile infernal stalk yielding a single Demonweed. Harvesting consumes the entire plant."
      ),
    ]
  end
end

@[Tool]
resource PlantDef < Resource do
  @[Export]
  property id : String = "greenleaf_plant"

  @[Export]
  property display_name : String = "Greenleaf Plant"

  @[Export]
  property seed_id : String = "greenleaf_seed"

  @[Export]
  property seed_display_name : String = "Greenleaf Seed"

  @[Export(multiline: true)]
  property description : String = ""

  @[ExportGroup("Yield & Growth")]
  @[Export]
  property yield_ingredient_id : String = "greenleaf"

  @[Export(range: 1_i64..12_i64, step: 1_i64)]
  property yield_count : Int64 = 4_i64

  @[Export(range: 1.0_f32..600.0_f32, step: 1.0_f32)]
  property grow_duration_sec : Float32 = Alchemy::DEFAULT_PLANT_GROW_SEC

  @[Export]
  property regrows_after_harvest : Bool = true

  @[ExportGroup("Seed & Vine Visuals")]
  @[Export]
  property seed_texture : Godot::Texture2D? = nil

  @[Export]
  property vine_stage_0_texture : Godot::Texture2D? = nil

  @[Export]
  property vine_stage_1_texture : Godot::Texture2D? = nil

  @[Export]
  property vine_stage_2_texture : Godot::Texture2D? = nil

  @[Export]
  property seed_color : Godot::Color = Godot::Color.new(0.58_f32, 0.88_f32, 0.22_f32, 1.0_f32)

  @[Export(range: 0.10_f32..1.50_f32, step: 0.02_f32)]
  property seed_world_size : Float32 = 0.30_f32

  @[Export]
  property generate_seed_fgd_entity : Bool = true

  def normalized_id : String
    Alchemy.normalize_ingredient_id(@id)
  end

  def normalized_seed_id : String
    Alchemy.normalize_ingredient_id(@seed_id)
  end

  def normalized_yield_id : String
    Alchemy.normalize_ingredient_id(@yield_ingredient_id)
  end

  def effective_display_name : String
    clean = @display_name.strip
    return clean unless clean.empty?
    normalized_id.split('_').reject(&.empty?).map(&.capitalize).join(' ')
  end

  def effective_seed_display_name : String
    clean = @seed_display_name.strip
    return clean unless clean.empty?
    normalized_seed_id.split('_').reject(&.empty?).map(&.capitalize).join(' ')
  end

  def to_spec : Alchemy::PlantSpec
    Alchemy::PlantSpec.new(
      id: normalized_id,
      display_name: effective_display_name,
      seed_id: normalized_seed_id,
      seed_display_name: effective_seed_display_name,
      yield_ingredient_id: normalized_yield_id,
      yield_count: @yield_count.to_i32.clamp(1, 16),
      grow_duration_sec: Math.max(@grow_duration_sec, 0.1_f32),
      regrows_after_harvest: @regrows_after_harvest,
      seed_color: @seed_color,
      seed_world_size: @seed_world_size.clamp(0.10_f32, 1.50_f32),
      generate_seed_fgd_entity: @generate_seed_fgd_entity,
      description: @description
    )
  end

  def apply_spec!(spec : Alchemy::PlantSpec) : self
    @id = spec.id
    @display_name = spec.display_name
    @seed_id = spec.seed_id
    @seed_display_name = spec.seed_display_name
    @description = spec.description
    @yield_ingredient_id = spec.yield_ingredient_id
    @yield_count = spec.yield_count.to_i64
    @grow_duration_sec = spec.grow_duration_sec
    @regrows_after_harvest = spec.regrows_after_harvest
    @seed_color = spec.seed_color
    @seed_world_size = spec.seed_world_size
    @generate_seed_fgd_entity = spec.generate_seed_fgd_entity
    self
  end

  def effective_seed_texture : Godot::Texture2D?
    if tex = @seed_texture
      return tex if !tex.pointer.null? && tex.alive?
    end
    if conv = Alchemy.load_default_seed_texture_for(normalized_seed_id)
      @seed_texture = conv
      return conv
    end
    Alchemy::PlaceholderTextures.for_color(normalized_seed_id, @seed_color)
  end

  def effective_vine_texture(stage : Int32) : Godot::Texture2D?
    clamped = stage.clamp(0, 2)
    explicit = case clamped
               when 0 then @vine_stage_0_texture
               when 1 then @vine_stage_1_texture
               else        @vine_stage_2_texture
               end
    if (tex = explicit) && !tex.pointer.null? && tex.alive?
      return tex
    end
    if loaded = Alchemy.load_default_vine_texture(clamped)
      case clamped
      when 0 then @vine_stage_0_texture = loaded
      when 1 then @vine_stage_1_texture = loaded
      else        @vine_stage_2_texture = loaded
      end
      return loaded
    end
    Alchemy::PlaceholderTextures.for_color("vine_#{clamped}", Godot::Color.new(0.45_f32, 0.72_f32, 0.25_f32, 1.0_f32))
  end
end

@[Tool]
resource PlantList < Resource do
  @[Export]
  property plants : ::Array(PlantDef) = [] of PlantDef

  @[Export]
  property target_fgd : Godot::Resource? = nil

  @[ExportToolButton("Sync FGD Seeds")]
  def sync_fgd_seeds : Void
    run_fgd_seed_sync
  end

  def run_fgd_seed_sync : Int32
    res = sync_fgd_seeds!(save_to_disk: true, export_trenchbroom_fgd: true)
    if res[:ok]
      Godot.print("[PlantList] Synced FGD seeds (removed #{res[:removed]}, added #{res[:added]}, total #{res[:total]} entities).")
      res[:added]
    else
      Godot.printerr("[PlantList] Failed to sync FGD seeds: #{res[:error]}")
      -1
    end
  end

  def populate_starter_defaults! : self
    @plants.clear
    Alchemy.starter_plant_specs.each do |spec|
      pdef = (!@pointer.null? && Godot::Bridge.init_done?) ? PlantDef.create : PlantDef.new
      pdef.apply_spec!(spec)
      if Godot::Bridge.init_done?
        pdef.seed_texture = Alchemy.load_default_seed_texture_for(spec.seed_id)
        pdef.vine_stage_0_texture = Alchemy.load_default_vine_texture(0)
        pdef.vine_stage_1_texture = Alchemy.load_default_vine_texture(1)
        pdef.vine_stage_2_texture = Alchemy.load_default_vine_texture(2)
      end
      @plants << pdef
    end
    self
  end

  def bind_available_textures! : self
    return self unless Godot::Bridge.init_done?
    @plants.each do |pdef|
      if (st = pdef.seed_texture).nil? || st.not_nil!.pointer.null? || !st.not_nil!.alive?
        pdef.seed_texture = Alchemy.load_default_seed_texture_for(pdef.normalized_seed_id)
      end
      if (v0 = pdef.vine_stage_0_texture).nil? || v0.not_nil!.pointer.null? || !v0.not_nil!.alive?
        pdef.vine_stage_0_texture = Alchemy.load_default_vine_texture(0)
      end
      if (v1 = pdef.vine_stage_1_texture).nil? || v1.not_nil!.pointer.null? || !v1.not_nil!.alive?
        pdef.vine_stage_1_texture = Alchemy.load_default_vine_texture(1)
      end
      if (v2 = pdef.vine_stage_2_texture).nil? || v2.not_nil!.pointer.null? || !v2.not_nil!.alive?
        pdef.vine_stage_2_texture = Alchemy.load_default_vine_texture(2)
      end
    end
    self
  end

  def ensure_defaults_if_empty! : self
    if @plants.empty?
      populate_starter_defaults!
    else
      bind_available_textures!
    end
    self
  end

  def find(plant_id : String) : PlantDef?
    key = Alchemy.normalize_ingredient_id(plant_id)
    return nil if key.empty?
    @plants.find { |item| item.normalized_id == key }
  end

  def find_by_seed_id(seed_id : String) : PlantDef?
    key = Alchemy.normalize_ingredient_id(seed_id)
    return nil if key.empty?
    @plants.find { |item| item.normalized_seed_id == key }
  end

  # Resolves a `PlantDef` matching either `plant_id`, `seed_id`, or `yield_ingredient_id`.
  def find_any(id_or_seed : String) : PlantDef?
    key = Alchemy.normalize_ingredient_id(id_or_seed)
    return nil if key.empty?
    find(key) || find_by_seed_id(key) || @plants.find { |item| item.normalized_yield_id == key }
  end

  def find_spec(plant_id : String) : Alchemy::PlantSpec?
    if found = find(plant_id)
      return found.to_spec
    end
    key = Alchemy.normalize_ingredient_id(plant_id)
    Alchemy.starter_plant_specs.find { |s| s.id == key }
  end

  def find_spec_by_seed_id(seed_id : String) : Alchemy::PlantSpec?
    if found = find_by_seed_id(seed_id)
      return found.to_spec
    end
    key = Alchemy.normalize_ingredient_id(seed_id)
    Alchemy.starter_plant_specs.find { |s| s.seed_id == key }
  end

  def find_any_spec(id_or_seed : String) : Alchemy::PlantSpec?
    if found = find_any(id_or_seed)
      return found.to_spec
    end
    key = Alchemy.normalize_ingredient_id(id_or_seed)
    return nil if key.empty?
    Alchemy.starter_plant_specs.find { |s| s.id == key || s.seed_id == key || s.yield_ingredient_id == key }
  end

  def seed_id?(candidate_id : String) : Bool
    !find_spec_by_seed_id(candidate_id).nil?
  end

  def build_fgd_seed_sync_payload : ::Array(Godot::Dictionary)
    payload = [] of Godot::Dictionary
    seen = Set(String).new
    @plants.each do |pdef|
      next unless pdef.generate_seed_fgd_entity
      sid = pdef.normalized_seed_id
      next if sid.empty? || !seen.add?(sid)
      d = Godot::Dictionary.new
      d["seed_id"] = sid
      d["plant_id"] = pdef.normalized_id
      d["display_name"] = pdef.effective_seed_display_name
      d["description"] = pdef.description
      d["color"] = pdef.seed_color
      d["world_size"] = pdef.seed_world_size.to_f64
      payload << d
    end
    payload
  end

  def sync_fgd_seeds!(
    fgd_override : Godot::Resource? = nil,
    save_to_disk : Bool = true,
    export_trenchbroom_fgd : Bool = false,
  ) : NamedTuple(ok: Bool, removed: Int32, added: Int32, total: Int32, error: String)
    unless Godot::Bridge.init_done?
      return {ok: false, removed: 0, added: 0, total: 0, error: "Godot runtime bridge not initialized"}
    end

    fgd_res : Godot::Resource? = fgd_override || @target_fgd
    if fgd_res.nil? || fgd_res.not_nil!.pointer.null?
      if Godot::ResourceLoader.exists(Alchemy::DEFAULT_PROJECT_FGD_PATH)
        loaded = Godot::ResourceLoader.load(Alchemy::DEFAULT_PROJECT_FGD_PATH)
        fgd_res = loaded unless loaded.pointer.null?
      end
    end

    guard_fgd = fgd_res
    if guard_fgd.nil? || guard_fgd.pointer.null? || !guard_fgd.alive?
      return {ok: false, removed: 0, added: 0, total: 0, error: "Target FuncGodotFGDFile could not be loaded"}
    end

    unless Godot::ResourceLoader.exists(Alchemy::FGD_SYNC_SCRIPT_PATH)
      return {ok: false, removed: 0, added: 0, total: 0, error: "Missing #{Alchemy::FGD_SYNC_SCRIPT_PATH}"}
    end

    sync_script = Godot::ResourceLoader.load(Alchemy::FGD_SYNC_SCRIPT_PATH)
    if sync_script.pointer.null?
      return {ok: false, removed: 0, added: 0, total: 0, error: "Failed to load #{Alchemy::FGD_SYNC_SCRIPT_PATH}"}
    end

    specs_arr = build_fgd_seed_sync_payload
    raw_ret = sync_script.call("sync_plant_seeds_fgd", guard_fgd, specs_arr, save_to_disk, export_trenchbroom_fgd)
    res_dict = raw_ret.as_dict rescue Godot::Dictionary.new
    ok = res_dict.has_key?("ok") ? (res_dict["ok"].as_bool rescue false) : false
    removed = res_dict.has_key?("removed") ? (res_dict["removed"].as_i64.to_i32 rescue 0) : 0
    added = res_dict.has_key?("added") ? (res_dict["added"].as_i64.to_i32 rescue 0) : 0
    total = res_dict.has_key?("total") ? (res_dict["total"].as_i64.to_i32 rescue 0) : 0
    err_msg = res_dict.has_key?("error") ? (res_dict["error"].as_s rescue "") : ""
    {ok: ok, removed: removed, added: added, total: total, error: err_msg}
  end

  @@cached_master : PlantList? = nil
  @@master_hook_registered : Bool = false

  protected def self.register_master_cleanup! : Void
    return if @@master_hook_registered
    @@master_hook_registered = true
    Godot::Bridge.register_shutdown_callback do
      @@cached_master = nil
    end
  end

  def self.load_master(reload : Bool = false) : PlantList
    if Godot::Bridge.init_done?
      register_master_cleanup!
      if !reload && (cached = @@cached_master) && !cached.pointer.null? && cached.alive?
        return cached
      end
      if Godot::ResourceLoader.exists(Alchemy::DEFAULT_PLANTS_PATH)
        cache_mode = reload ? Godot::ResourceLoader::CacheMode::CacheModeReplace : Godot::ResourceLoader::CacheMode::CacheModeReuse
        res = Godot::ResourceLoader.load(Alchemy::DEFAULT_PLANTS_PATH, "", cache_mode)
        if !res.pointer.null?
          if typed = Godot::Bridge.find_alive_instance(res.pointer).as?(PlantList)
            typed.ensure_defaults_if_empty!
            @@cached_master = typed
            return typed
          end
        end
      end
      inst = PlantList.create
      inst.populate_starter_defaults!
      @@cached_master = inst
      inst
    else
      inst = PlantList.new
      inst.populate_starter_defaults!
      inst
    end
  end
end
