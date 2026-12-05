require "lapis"
require "diorite/diorite"

include Godot

require "./core/hooks"
require "./core/godot_ext"
require "./core/helpers"
require "./core/entity_modules"
require "./core/expressions"
require "./entities/map_entities"
require "./entities/interactable"
require "./entities/button"
require "./entities/triggers"
require "./rebuild/rebuild_helpers"
require "./rebuild/path_import"
require "./areas/areas"

SolvinTrenchbroom.register_fgd("res://addons/solvin-trenchbroom/fgd/solvin_trenchbroom_fgd.tres", 0)
