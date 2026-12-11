require_relative "test_helper"

class ConfigTest < Minitest::Test
  def test_missing_settings_fall_back_to_defaults
    config = Garage::Config.deep_merge(Garage::Config::DEFAULTS, "models" => { "builder" => "haiku" })
    assert_equal({ "intake" => "sonnet", "spec-writer" => "sonnet", "builder" => "haiku" }, config["models"])
    assert_equal 3, config["max_rounds"]
  end

  def test_reviewers_are_replaced_as_a_whole
    config = Garage::Config.deep_merge(Garage::Config::DEFAULTS, "reviewers" => { "code" => { "when" => "always", "models" => {} } })
    assert_equal ["code"], config["reviewers"].keys
  end

  def test_add_missing_adds_new_keys_and_keeps_existing_values
    config, added = Garage::Config.add_missing("max_rounds" => 5, "models" => { "builder" => "haiku" }, "reviewers" => {})
    assert_equal 5, config["max_rounds"]
    assert_equal "haiku", config["models"]["builder"]
    assert_equal "sonnet", config["models"]["intake"]
    assert_equal %w[code security adversarial ux ui], config["reviewers"].keys
    assert_equal [false] * 5, config["reviewers"].values.map { |r| r["enabled"] }
    assert_includes added, "models.intake"
    assert_includes added, "labels"
    assert_includes added, "reviewers.code"
  end

  def test_add_missing_adds_a_new_reviewer_disabled_and_leaves_existing_ones_alone
    code = { "when" => "always", "models" => { "low" => "x" } }
    config, added = Garage::Config.add_missing("reviewers" => { "code" => code })
    assert_equal code, config["reviewers"]["code"]
    assert_equal false, config["reviewers"]["security"]["enabled"]
    assert_equal "security", config["reviewers"]["security"]["when"]
    assert_includes added, "reviewers.security"
    refute_includes added, "reviewers.code"
  end

  def test_add_missing_adds_the_adversarial_reviewer_disabled
    config, added = Garage::Config.add_missing("reviewers" => { "code" => { "when" => "always" } })
    assert_equal false, config["reviewers"]["adversarial"]["enabled"]
    assert_includes added, "reviewers.adversarial"
  end

  def test_adversarial_reviewer_default
    expected = { "when" => "always", "enabled" => false, "models" => { "low" => "sonnet", "medium" => "sonnet", "high" => "sonnet" } }
    assert_equal expected, Garage::Config::DEFAULTS["reviewers"]["adversarial"]
  end

  def test_ux_and_ui_reviewer_defaults
    sonnet = { "low" => "sonnet", "medium" => "sonnet", "high" => "sonnet" }
    assert_equal({ "when" => "ui", "enabled" => false, "models" => sonnet }, Garage::Config::DEFAULTS["reviewers"]["ux"])
    assert_equal({ "when" => "ui", "enabled" => false, "models" => { "low" => "haiku", "medium" => "sonnet", "high" => "sonnet" } },
                 Garage::Config::DEFAULTS["reviewers"]["ui"])
  end

  def test_add_missing_adds_the_ux_and_ui_reviewers_disabled
    config, added = Garage::Config.add_missing("reviewers" => { "code" => { "when" => "always" } })
    assert_equal [false, false], [config["reviewers"]["ux"]["enabled"], config["reviewers"]["ui"]["enabled"]]
    assert_includes added, "reviewers.ux"
    assert_includes added, "reviewers.ui"
  end

  def test_default_reviewers_are_enabled_except_the_optional_ones
    enabled = Garage::Config::DEFAULTS["reviewers"].transform_values { |r| r["enabled"] }
    assert_equal({ "code" => true, "security" => true, "adversarial" => false, "ux" => false, "ui" => false }, enabled)
  end
end
