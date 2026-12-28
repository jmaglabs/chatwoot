# The rules of a condition block in the test of the editor: labels and fields
# come from the test, the inbox counts as open and the customer as a follower.
class Crm::Chatbots::TestRules < Crm::Chatbots::Rules
  def initialize(labels:, fields:)
    super(nil)
    @labels = labels
    @fields = fields
  end

  private

  attr_reader :labels

  def field_value(field)
    @fields[field]
  end

  def open_now?
    true
  end

  def follows?
    true
  end
end
