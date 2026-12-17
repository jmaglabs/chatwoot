# Receives one lead for a lead source: finds or creates the contact, applies
# the labels, logs the delivery and dispatches `crm.lead_received` (which marks
# the contact as a lead).
#
# What else happens comes from the active lead rules "Lead chegou pela fonte de
# captação" of this source or of any source (CrmLeadRule.for_lead_source):
# - a conversation in the target inbox of the first rule that has one (no
#   message is ever sent to the customer);
# - one card per funnel, in the stage and with the assignee of the first rule
#   of that funnel (so two rules never make two cards in the same funnel).
# Without a rule the lead is still received, with no card.
#
# A lead without a required field of the source (Crm::LeadSources::FieldConfig)
# or with a custom value that does not fit its type is refused; error_fields
# lists the form names, and error_message explains it in the account language.
# Custom values go to the contact custom attributes (blank ones only) and to
# the card description.
#
#   Crm::LeadSources::Intake.new(source, params, remote_ip: ip).perform
#   Crm::LeadSources::Intake.new(source, {}, remote_ip: ip, test: true).perform
class Crm::LeadSources::Intake
  Result = Struct.new(:event, :task, :tasks, :contact, :conversation, :error_code, :error_fields, :error_message,
                      keyword_init: true) do
    def ok?
      event.present? && !event.status_rejected?
    end
  end

  TEST_NAME = 'Lead de teste'.freeze
  TEST_EMAIL = 'lead-de-teste@example.com'.freeze
  EMAIL_FORMAT = Devise.email_regexp

  def initialize(source, params, remote_ip:, test: false)
    @source = source
    @account = source.account
    @payload = Crm::LeadSources::FieldExtractor.normalize_payload(params)
    @remote_ip = remote_ip
    @test = test
    @warning = nil
    @custom = { values: {}, invalid: [] }
  end

  def perform
    fields = @test ? test_fields : extract_fields
    problem = Crm::LeadSources::FieldCheck.new(@source, fields, @custom, test: @test).problem
    return reject(*problem) if problem

    @rules = @source.rules.includes(:funnel, :stage, :target_inbox, :assignee).to_a
    result = ActiveRecord::Base.transaction { create_lead(fields) }
    dispatch_events(result)
    result
  end

  private

  def extract_fields
    extractor = Crm::LeadSources::FieldExtractor.new(@source, @payload)
    raw = extractor.perform
    @custom = extractor.custom_fields
    @extras = extractor.extra_fields
    {
      name: raw['name'],
      email: normalize_email(raw['email']),
      phone: raw['phone'].present? ? Crm::LeadSources::PhoneNormalizer.call(raw['phone'], account: @account) : nil,
      raw_email: raw['email'], raw_phone: raw['phone'],
      title: raw['title'], value: raw['value'], notes: raw['notes'], custom_attributes: @custom[:values]
    }
  end

  def test_fields
    @extras = {}
    { name: TEST_NAME, email: TEST_EMAIL, phone: nil, title: TEST_NAME, value: nil,
      notes: translate(:test_notes) }
  end

  def normalize_email(email)
    email = email.to_s.strip.downcase
    email.match?(EMAIL_FORMAT) ? email : nil
  end

  def create_lead(fields)
    contact = Crm::LeadSources::ContactResolver.new(@account, fields).perform
    # A test card can move between stages, but has no delivery channel.
    conversation = open_conversation(contact) unless @test
    @warning ||= 'no_rule' if @rules.empty?
    tasks = create_tasks(fields, contact, conversation)
    apply_labels(contact, conversation) unless @test
    event = record_event(@test ? :test : :accepted, error_code: @warning, contact: contact, task: tasks.first)
    bump_counters unless @test
    Result.new(event: event, task: tasks.first, tasks: tasks, contact: contact, conversation: conversation, error_code: @warning)
  end

  # The conversation is optional: when the inbox cannot hold it (for example a
  # WhatsApp inbox and a lead without phone) the card is still created.
  def open_conversation(contact)
    inbox = @rules.filter_map(&:target_inbox).first
    return if inbox.blank?

    conversation = Crm::Leads::ConversationOpener.new(contact, inbox).perform
    @warning ||= 'conversation_not_created' if conversation.blank?
    conversation
  end

  def create_tasks(fields, contact, conversation)
    @rules.select(&:funnel).uniq(&:funnel_id).filter_map do |rule|
      stage = rule.target_stage
      if stage.blank?
        @warning ||= 'stage_missing'
        next
      end

      create_task(rule, stage, fields, contact, conversation)
    end
  end

  def create_task(rule, stage, fields, contact, conversation)
    funnel = rule.funnel
    # A conversation already linked to a card of this funnel (inbox with a
    # single conversation per contact) stays with its card.
    conversation = nil if conversation && funnel.tasks.exists?(conversation_id: conversation.id)
    task = funnel.tasks.new(
      account_id: @account.id, title: task_title(fields), description: task_description(fields),
      conversation: conversation
    )
    task.contact = contact if conversation.blank?
    task.assignee = assignee_for(rule, funnel)
    task.place!(stage, 0)
  end

  def task_title(fields)
    title = fields[:title].presence || translate(:title, name: contact_label(fields))
    title.truncate(255)
  end

  def contact_label(fields)
    fields[:name].presence || fields[:email].presence || fields[:phone].presence || fields[:raw_email].presence || fields[:raw_phone]
  end

  def task_description(fields)
    lines = []
    lines << fields[:notes] if fields[:notes].present?
    lines << translate(:value, value: fields[:value]) if fields[:value].present?
    lines.concat(custom_lines)
    lines.concat(unparsed_contact_lines(fields))
    if @extras.present?
      lines << translate(:other_fields)
      lines.concat(@extras.map { |key, value| "#{key}: #{value}" })
    end
    lines << translate(:source, name: @source.name)
    lines.join("\n").truncate(10_000)
  end

  def custom_lines
    @source.enabled_custom_fields.filter_map do |field|
      next unless @custom[:values].key?(field['key'])

      value = @custom[:values][field['key']]
      value = translate(value ? :yes : :no) if [true, false].include?(value)
      "#{field['label']}: #{value}"
    end
  end

  # Values that could not be used as e-mail/phone are kept on the card.
  def unparsed_contact_lines(fields)
    lines = []
    lines << translate(:raw_email, value: fields[:raw_email]) if fields[:raw_email].present? && fields[:email].blank?
    lines << translate(:raw_phone, value: fields[:raw_phone]) if fields[:raw_phone].present? && fields[:phone].blank?
    lines
  end

  def assignee_for(rule, funnel)
    assignee = rule.assignee
    return assignee if assignee.present? && funnel.assignable_user?(assignee)

    funnel.next_round_robin_assignee! if funnel.auto_assign_task
  end

  def apply_labels(contact, conversation)
    return if @source.labels.blank?

    conversation&.add_labels(@source.labels)
    contact.add_labels(@source.labels)
  end

  def bump_counters
    now = Time.current
    CrmLeadSource.where(id: @source.id).update_all(['received_count = received_count + 1, last_received_at = ?', now]) # rubocop:disable Rails/SkipsModelValidations
  end

  def record_event(status, error_code: nil, contact: nil, task: nil, error_fields: [])
    CrmLeadSourceEvent.create!(
      account_id: @account.id, lead_source: @source, status: status, error_code: error_code, error_fields: error_fields,
      contact: contact, task: task, payload_excerpt: CrmLeadSourceEvent.excerpt(@payload),
      remote_ip_hash: CrmLeadSourceEvent.hash_ip(@remote_ip), created_at: Time.current
    )
  end

  def reject(error_code, error_fields = [])
    error_fields = error_fields.map { |name| name.to_s.truncate(100) }.first(30)
    event = record_event(:rejected, error_code: error_code, error_fields: error_fields)
    Result.new(event: event, tasks: [], error_code: error_code, error_fields: error_fields,
               error_message: Crm::LeadSources::FieldCheck.message(@account, error_code, error_fields))
  end


  def dispatch_events(result)
    @source.reload
    Rails.configuration.dispatcher.dispatch(
      Events::Types::CRM_LEAD_RECEIVED, Time.zone.now,
      lead_source: @source, task: result.task, contact: result.contact, conversation: result.conversation,
      account: @account, test: @test
    )
    result.tasks.each { |task| route_event(task) }
  end

  # The funnel event routes ("Para onde o card vai") are built in another
  # branch; they run only when present.
  def route_event(task)
    return unless defined?(Crm::Funnels::EventRouter)

    Crm::Funnels::EventRouter.call(event: 'lead_received', task: task)
  rescue StandardError => e
    Rails.logger.warn("[CRM lead sources] event routing failed for task #{task&.id}: #{e.class}")
  end

  # Card texts follow the account language (English when it has no texts).
  def translate(key, **)
    locale = @account.locale.presence
    locale = :en unless locale && I18n.exists?("crm_lead_sources.intake.#{key}", locale)
    I18n.t("crm_lead_sources.intake.#{key}", **, locale: locale)
  end
end
