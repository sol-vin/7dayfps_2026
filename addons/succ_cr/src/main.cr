require "./succ_cr"

# In non-release builds, load in-editor test suites so they register with Lapis::Test
# and appear in the Crystal Editor Hub (Unit Test Runner tab)
{% unless flag?(:release) %}
  ARGV.clear
  # require "../spec/editor/**" # omitted when installed as addon without spec/editor
  require "./docs"
{% end %}
