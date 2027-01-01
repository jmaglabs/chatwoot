# Fills the variables of a follow-up message ({{contact.name}},
# {{contact.first_name}}, {{agent.name}}, {{inbox.name}}). Missing values become
# empty, and the spaces left behind are tidied up. Inserted values stay as text.
class Crm::Followups::Template
  def self.render(content, conversation)
    new(conversation).render(content)
  end

  # A value put inside a message is not part of the template: the message is
  # still rendered once more when created, and that must not read the value.
  def self.plain(value)
    value.to_s.gsub(/\{(?=[{%])/, '{ ')
  end

  def initialize(conversation)
    @conversation = conversation
  end

  def render(content)
    text = content.to_s.gsub(Crm::Followups::StepsValidator::VARIABLE_PATTERN) { self.class.plain(values[Regexp.last_match(1)]) }
    text.lines.map { |line| tidy(line) }.join.strip
  end

  private

  def values
    @values ||= begin
      contact_name = @conversation.contact&.real_name.to_s.strip
      assignee = @conversation.assignee
      {
        'contact.name' => contact_name,
        'contact.first_name' => contact_name.split(/\s+/).first,
        'agent.name' => assignee.respond_to?(:available_name) ? assignee.available_name : assignee&.name,
        'inbox.name' => @conversation.inbox&.name
      }
    end
  end

  # "Oi , tudo bem?" -> "Oi, tudo bem?" when a variable came out empty.
  def tidy(line)
    newline = line.end_with?("\n") ? "\n" : ''
    body = line.chomp.gsub(/[ \t]{2,}/, ' ').gsub(/ +([,.!?;:])/, '\1')
    "#{body}#{newline}"
  end
end
