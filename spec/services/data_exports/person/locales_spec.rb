require 'rails_helper'

RSpec.describe 'Person export translations' do # rubocop:disable RSpec/DescribeClass
  def keys(hash, prefix = nil)
    hash.flat_map { |key, value| value.is_a?(Hash) ? keys(value, [prefix, key].compact.join('.')) : [[prefix, key].compact.join('.')] }
  end

  def texts(locale)
    I18n.backend.send(:init_translations) unless I18n.backend.initialized?
    I18n.t('person_exports', locale: locale)
  end

  it 'has the same keys in English and in Brazilian Portuguese' do
    expect(keys(texts(:pt_BR))).to match_array(keys(texts(:en)))
  end

  it 'names every section', :aggregate_failures do
    (DataExports::Person::Records::SECTIONS + %i[person conversations not_included]).each do |name|
      expect(texts(:pt_BR)[:sections]).to have_key(name)
    end
  end

  it 'translates every fixed value the summary can show' do
    enums = [Contact.contact_types, Conversation.statuses, Conversation.priorities, CrmTask.priorities, CrmLeadSourceEvent.statuses,
             ConversationVideoCall.statuses, CrmFollowupRun.statuses, CrmOutboundMessage.statuses, ConversationReminder.statuses].flat_map(&:keys)
    lists = [CrmConversionEvent::STATUSES, TwilioVoiceCall::STATUSES, WhatsappVoiceCall::STATUSES, WhatsappVoiceCall::DIRECTIONS,
             CrmCampaignRecipient::STATUSES, CrmContactMemory::SOURCES, CrmContactMemory::KINDS, CrmLeadMark::ORIGINS,
             CrmLeadMark::STATUSES, CrmLeadMark::TEMPERATURES, CrmLeadMark::LOST_REASONS, CrmLeadChange::FIELDS,
             CrmAiHandoff::REASONS, CrmAiHandoff::STATUSES, CrmContactOptOut::REASONS, 'whatsapp_marketing', CrmKnowledgeSuggestion::STATUSES].flatten
    expect((enums + lists).uniq - texts(:pt_BR)[:values].keys.map(&:to_s)).to be_empty
  end
end
