require 'json'

class Greeter
  def initialize(name)
    @name = name
  end

  def greet
    puts "hi #{@name}"
  end
end

Greeter.new('joanna').greet
