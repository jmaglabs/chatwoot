# Anonymizes one contact (LGPD). Cannot be undone.
#
# - Profile: name, e-mail, phone, identifier, photo, location and personal
#   attributes become neutral values ("Contato anonimizado #ID").
# - Channel IDs (contact_inboxes.source_id) become random codes: a new message
#   from the person opens a new contact, it does not land in this one.
# - Free text (messages, notes, cases, tasks, AI summaries, surveys...) keeps
#   its shape but the personal data in it is masked (Lgpd::TextMasker).
# - Attachments, call recordings and transcriptions, AI memories, form answers
#   and PDF/ZIP copies are deleted.
# - Scheduled work for the person (follow-ups, queued messages, campaigns,
#   reminders, AI actions waiting for approval) is cancelled.
# - Counts, times, ratings, stages and values stay, so the reports do not change.
# - Webhook audit logs (kept 30 days, not linked by contact) that carry the
#   person's phone, e-mail, channel ID or identifier are masked too, and so is
#   the meta of the notifications of the person's conversations.
#
# Every write skips callbacks (update_columns/update_all): no webhook or
# integration receives the old values. The profile changes last, so a run cut
# short starts again with the original values and repeats only what is left.
# Lgpd::Coverage lists what happens to each table linked to a contact.
# rubocop:disable Rails/SkipsModelValidations
class Lgpd::ContactAnonymizer # rubocop:disable Metrics/ClassLength
  BATCH_SIZE = 200
  DROPPED_CONVERSATION_KEYS = %w[browser referer browser_language].freeze
  # Webhook audit logs expire in 30 days (one more day of margin).
  LOG_WINDOW = 31.days
  # Shorter values match too much text to look for them in the logs.
  MIN_SEARCH_TERM = 6

  attr_reader :counts

  def initialize(contact)
    @contact = contact
    @account = contact.account
    @counts = Hash.new(0)
    known = known_values
    @masker = Lgpd::TextMasker.new(**known, identifiers: known[:identifiers] + instagram_names, locale: locale)
    @search_terms = search_terms(known)
  end

  def perform
    I18n.with_locale(locale) do
      cancel_scheduled
      anonymize_messages
      anonymize_conversations
      anonymize_records
      anonymize_calls
      anonymize_logs
      delete_copies
      anonymize_profile
    end
    counts.to_h
  end

  private

  def locale
    @account.locale.presence_in(I18n.available_locales.map(&:to_s)) || I18n.default_locale
  end

  def known_values
    names = [@contact.name, [@contact.name, @contact.middle_name, @contact.last_name].compact_blank.join(' '),
             @contact.middle_name, @contact.last_name]
    source_ids = @contact.contact_inboxes.pluck(:source_id)
    { names: names, emails: [@contact.email, *source_ids.grep(Lgpd::TextMasker::EMAIL)],
      phones: [@contact.phone_number, *source_ids.select { |id| id.to_s.gsub(/\D/, '').length.between?(8, 15) && id.to_s !~ /[a-z]{3}/i }],
      identifiers: [@contact.identifier, *InstagramComment.of_contact(@contact).distinct.pluck(:from_external_id)] }
  end

  # The masker leaves short values alone; with the @ they cannot be another word.
  def instagram_names
    InstagramComment.usernames_of(@contact).map { |name| name.length < 4 ? "@#{name}" : name }
  end

  # Exact values of the person to find the log rows: phone (with and without
  # +), e-mail, channel IDs and identifier. Names and Instagram profiles are left out: too common.
  def search_terms(known)
    phones = known[:phones].compact_blank.flat_map { |phone| [phone.to_s, phone.to_s.delete('+')] }
    (phones + known[:emails] + known[:identifiers] + @contact.contact_inboxes.pluck(:source_id))
      .compact_blank.map(&:to_s).uniq.select { |term| term.length >= MIN_SEARCH_TERM }
  end

  def conversation_ids
    @conversation_ids ||= Conversation.where(account_id: @account.id, contact_id: @contact.id).pluck(:id)
  end

  def in_conversations(model)
    model.where(conversation_id: conversation_ids)
  end

  def owned(model)
    model.where(account_id: @account.id, contact_id: @contact.id)
  end

  # Linked to the contact, or to one of its conversations.
  def linked(model)
    scope = model.where(account_id: @account.id)
    scope.where(contact_id: @contact.id).or(scope.where(conversation_id: conversation_ids))
  end

  # Text columns masked row by row, without callbacks. `limits` keeps a
  # string column inside its size (the markers can be longer than the data).
  def mask_rows(scope, columns, counter = nil, limits: {})
    scope.in_batches(of: BATCH_SIZE) do |batch|
      batch.each do |row|
        changes = masked_columns(row, columns, limits)
        next if changes.empty?

        row.update_columns(changes)
        @counts[counter] += 1 if counter
      end
    end
  end

  def masked_columns(row, columns, limits)
    columns.each_with_object({}) do |column, result|
      value = row[column]
      masked = @masker.mask(value)
      masked = masked.truncate(limits[column]) if limits[column] && masked.is_a?(String)
      result[column] = masked if masked != value
    end
  end

  def cancel_scheduled
    now = Time.current
    cancelled = [
      linked(CrmFollowupRun).active.update_all(status: CrmFollowupRun.statuses[:cancelled], end_reason: 'lgpd', ended_at: now, updated_at: now),
      in_conversations(CrmOutboundMessage).queued.update_all(status: CrmOutboundMessage.statuses[:cancelled], error_code: 'lgpd', updated_at: now),
      linked(CrmCampaignRecipient).where(status: %w[pending queued]).update_all(status: 'cancelled', error_code: 'lgpd', updated_at: now),
      in_conversations(ConversationReminder).pending.update_all(status: ConversationReminder.statuses[:cancelled], cancelled_reason: 'lgpd',
                                                                updated_at: now),
      cancel_macro_runs,
      # Refused: what waits for the team would be sent with the masked values.
      in_conversations(CrmAiActionApproval).where(status: 'pending').update_all(status: 'refused', decided_at: now, updated_at: now)
    ]
    @counts['scheduled_cancelled'] += cancelled.sum
  end

  def cancel_macro_runs
    in_conversations(MacroRun).active.each { |run| run.finish!(:cancelled, 'lgpd') }.size
  end

  def messages
    scope = Message.unscope(:order).where(account_id: @account.id)
    scope.where(conversation_id: conversation_ids).or(scope.where(sender_type: 'Contact', sender_id: @contact.id))
  end

  def anonymize_messages
    messages.includes(:attachments).find_each(batch_size: BATCH_SIZE) do |message|
      removed = remove_attachments(message)
      changes = masked_message(message)
      changes['content'] = I18n.t('lgpd.removed_attachment') if removed.positive? && (changes['content'] || message.content).blank?
      next if changes.empty?

      message.update_columns(changes)
      @counts['messages'] += 1
    end
  end

  def masked_message(message)
    %w[content processed_message_content content_attributes additional_attributes].each_with_object({}) do |column, result|
      value = message[column]
      masked = @masker.mask(value)
      result[column] = masked if masked != value
    end
  end

  # Attachment#destroy purges the file from the storage later.
  def remove_attachments(message)
    removed = message.attachments.each(&:destroy!).size
    @counts['attachments'] += removed
    removed
  end

  def anonymize_conversations
    Conversation.where(id: conversation_ids).find_each(batch_size: BATCH_SIZE) do |conversation|
      additional = @masker.mask((conversation.additional_attributes || {}).except(*DROPPED_CONVERSATION_KEYS))
      custom = @masker.mask(conversation.custom_attributes || {})
      next if additional == conversation.additional_attributes && custom == conversation.custom_attributes

      conversation.update_columns(additional_attributes: additional, custom_attributes: custom)
      @counts['conversations'] += 1
    end
  end

  def anonymize_records
    mask_rows(owned(Note), %w[content], 'notes')
    mask_rows(linked(CrmTask), %w[title description], 'tasks')
    mask_rows(owned(CsatSurveyResponse), %w[feedback_message csat_review_notes], 'other_records')
    mask_rows(in_conversations(ConversationReminder), %w[note], 'other_records')
    anonymize_cases
    anonymize_crm_records
    anonymize_instagram_comments
    @counts['ai_memories'] += owned(CrmContactMemory).delete_all
    anonymize_technical_records
  end

  # The answers in the same threads may name the person too.
  def anonymize_instagram_comments
    comments = InstagramComment.of_contact(@contact)
    threads = comments.pluck(:parent_external_id, :external_id).map { |parent_id, id| parent_id || id }
    in_threads = InstagramComment.where(account_id: @account.id).in_thread(threads)
    mask_rows(in_threads, %w[text])
    mask_rows(InstagramCommentAutomationRun.where(instagram_comment_id: in_threads.select(:id)), %w[ai_reply])
    code = "#{InstagramComment::ANONYMIZED_PREFIX}#{SecureRandom.hex(16)}"
    runs = InstagramCommentAutomationRun.where(instagram_comment_id: comments.select(:id))
    runs.where(needs_approval: true, finished_at: nil).update_all(finished_at: Time.current, error_code: 'ai_discarded')
    runs.update_all(person_external_id: code)
    @counts['other_records'] += comments.update_all(username: nil, permalink: nil, from_external_id: code)
  end

  def anonymize_crm_records
    mask_rows(owned(ContactBlacklistEntry), %w[reason], 'other_records')
    mask_rows(owned(CrmLeadMark), %w[origin_name lost_reason_text], 'other_records')
    mask_rows(owned(CrmLeadChange), %w[reason_text], 'other_records')
    clear_lead_codes
    mask_rows(in_conversations(CrmAiHandoff), %w[summary pending_question], 'other_records')
    mask_rows(owned(CrmKnowledgeSuggestion), %w[title content], 'other_records')
    mask_rows(in_conversations(CrmOutboundMessage), %w[content payload], 'other_records')
    mask_rows(in_conversations(CrmAiAuditReview), %w[summary improvement excerpt call_data], 'other_records')
    analysis = CrmAiConversationAnalysis
    mask_rows(in_conversations(analysis), %w[reason next_step], 'other_records',
              limits: { 'reason' => analysis::REASON_CHARS, 'next_step' => analysis::NEXT_STEP_CHARS })
    anonymize_ai_team
  end

  # Equipe de IA: what the agents did and the chat with the team. Linked by
  # conversation, or by the person's exact values in the text.
  def anonymize_ai_team
    activities = account_text_matches(CrmAiTeamActivity, %w[summary payload result])
    mask_rows(activities, %w[summary payload result], 'other_records', limits: { 'summary' => CrmAiTeamActivity::SUMMARY_LENGTH })
    mask_rows(account_text_matches(CrmAiTeamMessage, %w[content actions]), %w[content actions], 'other_records')
  end

  def account_text_matches(model, columns)
    scope = model.where(account_id: @account.id)
    linked = scope.where(conversation_id: conversation_ids)
    return linked if @search_terms.empty?

    linked.or(scope.where(text_condition(columns), patterns: search_patterns))
  end

  # Form answers, IP and ad click codes: they point to the person.
  def clear_lead_codes
    lead_events = owned(CrmLeadSourceEvent)
    @counts['other_records'] += lead_events.where.not(payload_excerpt: {}).or(lead_events.where.not(remote_ip_hash: nil))
                                           .update_all(payload_excerpt: {}, remote_ip_hash: nil)
    @counts['other_records'] += linked(CrmAdClick).where.not(ctwa_clid: nil).update_all(ctwa_clid: nil)
    @counts['other_records'] += linked(CrmConversionEvent).where.not(ctwa_clid: nil).update_all(ctwa_clid: nil)
  end

  def anonymize_cases
    cases = in_conversations(SupportCase)
    mask_rows(cases, %w[title details resolution pending_question], 'other_records')
    mask_rows(SupportCaseEvent.where(support_case_id: cases.select(:id)), %w[content customer_text], 'other_records')
  end

  # Technical rows that may repeat a piece of what the person wrote.
  def anonymize_technical_records
    mask_rows(in_conversations(CrmAiRun), %w[steps])
    mask_rows(in_conversations(CrmAiActionApproval), %w[arguments])
    mask_rows(in_conversations(CrmChatbotRun), %w[state])
    mask_rows(linked(CrmFollowupRun), %w[state cursor])
    mask_rows(MessageStatusEvent.where(message_id: messages.select(:id)), %w[external_error])
    mask_rows(in_conversations(WhatsappServiceWindowEvent), %w[details])
  end

  def anonymize_calls
    linked(WhatsappVoiceCall).find_each(batch_size: BATCH_SIZE) { |call| anonymize_whatsapp_call(call) }
    linked(TwilioVoiceCall).find_each(batch_size: BATCH_SIZE) do |call|
      @counts['recordings'] += call.purge_recordings!
      call.update_columns(from_number: @masker.mask(call.from_number), to_number: @masker.mask(call.to_number),
                          details: @masker.mask(call.details), error_message: @masker.mask(call.error_message))
      @counts['calls'] += 1
    end
  end

  def anonymize_whatsapp_call(call)
    @counts['recordings'] += call.capture_states.size
    call.purge_captures!
    call.update_columns(sdp_offer: nil, sdp_answer: nil, details: @masker.mask(call.reload.details))
    @counts['calls'] += 1
  end

  # Webhook audit logs and notifications. The inbound logs have no account:
  # only the rows with one of the person's exact values are touched.
  def anonymize_logs
    unless @search_terms.empty?
      mask_rows(log_matches(InboundWebhookDelivery.all, %w[request_data response_data]), %w[request_data response_data], 'logs')
      mask_rows(log_matches(OutboundWebhookDelivery.where(account_id: @account.id), %w[request_data attempts_data]),
                %w[request_data attempts_data], 'logs')
    end
    mask_rows(Notification.where(account_id: @account.id, primary_actor_type: 'Conversation', primary_actor_id: conversation_ids)
                          .where.not(meta: {}), %w[meta], 'logs')
  end

  def log_matches(scope, columns)
    scope.where(created_at: LOG_WINDOW.ago..).where(text_condition(columns), patterns: search_patterns)
  end

  def search_patterns
    @search_patterns ||= @search_terms.map { |term| "%#{ActiveRecord::Base.sanitize_sql_like(term)}%" }
  end

  def text_condition(columns)
    "(#{columns.map { |column| "#{column}::text LIKE ANY (ARRAY[:patterns])" }.join(' OR ')})"
  end

  # PDF of a conversation and ZIP of the person's data: copies, deleted now.
  def delete_copies
    in_conversations(ConversationExport).find_each do |export|
      export.file.purge if export.file.attached?
      export.delete
      @counts['copies'] += 1
    end
    DataExport.where(account_id: @account.id, data_type: 'person').where("export_options ->> 'contact_id' = ?", @contact.id.to_s)
              .find_each do |export|
      export.export_file.purge if export.export_file.attached?
      export.update_columns(artifacts_expired_at: Time.current)
      @counts['copies'] += 1
    end
  end

  def anonymize_profile
    # Before the addresses go away: the person stays in the blacklist, only as hashes.
    ContactBlacklist.sync!(@contact)
    Contact.transaction do
      @contact.contact_inboxes.find_each do |contact_inbox|
        contact_inbox.update_columns(source_id: "lgpd-#{SecureRandom.hex(16)}", pubsub_token: SecureRandom.base58(24))
      end
      @contact.update_columns(
        name: I18n.t('lgpd.anonymized_name', id: @contact.id), middle_name: '', last_name: '', email: nil, phone_number: nil,
        identifier: nil, location: '', country_code: '', custom_attributes: {}, verified_attributes: {},
        additional_attributes: { 'lgpd_anonymized_at' => Time.current.iso8601 }, updated_at: Time.current
      )
      # Again: the AI may have written a note since the first time, and from here on it does not (the contact is marked).
      @counts['ai_memories'] += owned(CrmContactMemory).delete_all
    end
    @contact.avatar.purge_later if @contact.avatar.attached?
    @counts['profile'] = 1
  end
end
# rubocop:enable Rails/SkipsModelValidations
