class Calculator
  def add(a, b) = a + b
  def subtract(a, b) = a - b
  def multiply(a, b) = a * b

  def divide(a, b)
    raise ZeroDivisionError, "cannot divide by zero" if b.zero?
    a.fdiv(b)
  end

  def chain(start = 0) = Chain.new(self, start)

  class Chain
    def initialize(calculator, value)
      @calculator = calculator
      @value = value
    end

    def add(n) = Chain.new(@calculator, @calculator.add(@value, n))
    def subtract(n) = Chain.new(@calculator, @calculator.subtract(@value, n))
    def multiply(n) = Chain.new(@calculator, @calculator.multiply(@value, n))
    def divide(n) = Chain.new(@calculator, @calculator.divide(@value, n))

    def result = @value
  end
end
