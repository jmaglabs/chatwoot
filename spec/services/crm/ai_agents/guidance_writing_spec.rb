require 'rails_helper'

RSpec.describe Crm::AiAgents::GuidanceWriting do
  def conversation_on(inbox)
    instance_double(Conversation, inbox: inbox)
  end

  it 'writes for WhatsApp without heavy formatting' do
    inbox = instance_double(Inbox, whatsapp?: true)

    expect(described_class.format_rule(conversation_on(inbox))).to eq(described_class::WHATSAPP_FORMAT)
    expect(described_class::WHATSAPP_FORMAT).to include('no headings, tables or Markdown links', '*text*')
  end

  it 'writes for WhatsApp through Twilio the same way' do
    inbox = instance_double(Inbox, whatsapp?: false, twilio_whatsapp?: true)

    expect(described_class.format_rule(conversation_on(inbox))).to eq(described_class::WHATSAPP_FORMAT)
  end

  it 'writes plain text on the other channels' do
    inbox = instance_double(Inbox, whatsapp?: false, twilio_whatsapp?: false)

    expect(described_class.format_rule(conversation_on(inbox))).to eq(described_class::PLAIN_FORMAT)
  end

  it 'lists every rule, one per line, ending with the format of the channel' do
    inbox = instance_double(Inbox, whatsapp?: false, twilio_whatsapp?: false)
    lines = described_class.rules(conversation_on(inbox)).lines.map(&:chomp)

    expect(lines.size).to eq(described_class::WRITING_RULES.size + 3)
    expect(lines).to all(start_with('- '))
    expect(lines.first).to eq("- #{described_class::FACTS_RULE}")
    expect(lines.last).to eq("- #{described_class::PLAIN_FORMAT}")
  end
end
