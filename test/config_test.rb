require_relative "test_helper"

class ConfigTest < Minitest::Test
  def test_missing_settings_fall_back_to_defaults
    config = Factory::Config.deep_merge(Factory::Config::DEFAULTS, "models" => { "builder" => "haiku" })
    assert_equal({ "intake" => "sonnet", "spec-writer" => "sonnet", "builder" => "haiku" }, config["models"])
    assert_equal 3, config["max_rounds"]
  end

  def test_reviewers_are_replaced_as_a_whole
    config = Factory::Config.deep_merge(Factory::Config::DEFAULTS, "reviewers" => { "code" => { "when" => "always", "models" => {} } })
    assert_equal ["code"], config["reviewers"].keys
  end

  def test_add_missing_adds_new_keys_and_keeps_existing_values
    config, added = Factory::Config.add_missing("max_rounds" => 5, "models" => { "builder" => "haiku" }, "reviewers" => {})
    assert_equal 5, config["max_rounds"]
    assert_equal "haiku", config["models"]["builder"]
    assert_equal "sonnet", config["models"]["intake"]
    assert_equal({}, config["reviewers"])
    assert_includes added, "models.intake"
    assert_includes added, "labels"
    refute_includes added, "reviewers.code"
  end
end
