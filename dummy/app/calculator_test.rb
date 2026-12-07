require "minitest/autorun"
require_relative "calculator"

class CalculatorTest < Minitest::Test
  def setup
    @calc = Calculator.new
  end

  def test_add
    assert_equal 5, @calc.add(2, 3)
  end

  def test_subtract
    assert_equal(-1, @calc.subtract(2, 3))
  end

  def test_multiply
    assert_equal 6, @calc.multiply(2, 3)
  end

  def test_divide
    assert_in_delta 2.5, @calc.divide(5, 2)
  end

  def test_divide_by_zero
    assert_raises(ZeroDivisionError) { @calc.divide(1, 0) }
  end

  def test_chain_add_and_multiply
    assert_equal 16, @calc.chain(5).add(3).multiply(2).result
  end

  def test_chain_defaults_to_zero
    assert_equal 5, @calc.chain.add(5).result
  end

  def test_chain_divide
    assert_in_delta 2.5, @calc.chain(5).divide(2).result
  end

  def test_chain_subtract
    assert_equal(-1, @calc.chain(2).subtract(3).result)
  end

  def test_chain_divide_by_zero_raises_at_step
    assert_raises(ZeroDivisionError) { @calc.chain(1).divide(0) }
  end

  def test_chain_base_is_reused_without_change
    base = @calc.chain(10)
    assert_equal 11, base.add(1).result
    assert_equal 20, base.multiply(2).result
    assert_equal 10, base.result
  end

  def test_chain_steps_return_new_objects
    base = @calc.chain(10)
    stepped = base.add(1)
    refute_same base, stepped
    assert_equal 10, base.result
  end
end
