# Ads of the imported conversations. The importer writes the Meta `referral` on the first customer message of a
# conversation that came from an ad (docs/inbox-history-import.md), with insert_all, so what a live message does
# after it is created never ran for those messages:
# - the click on the ads page (Crm::Ads::Tracker), here with the original date of the message;
# - the copy of the ad picture (MessageAdThumbnail), here only when the Meta link still works; when it no longer
#   works, the message shows the picture already kept for the same ad, if there is one;
# - the lead mark of the WhatsApp ad rule (Crm::Leads::RuleEngine), here only the mark, with the date of the
#   click, as "apply to old contacts" does (Crm::Leads::ExistingContacts): no funnel card, no conversation.
# Nothing is sent and no conversation changes (status, unread, assignee, last activity): the message and the
# picture are written without callbacks or touches. Safe to run again: a message with a click is passed over.
# A referral of a post (source_type "post", a boosted or organic publication) is not an ad: it keeps its card on the
# message but gets no click, picture or lead here; it is only counted (ad_posts_left_out).
# rubocop:disable Rails/SkipsModelValidations -- writes without callbacks on purpose, see above
class InboxHistoryImport::AdClicks
  IMPORTED_SQL = "messages.additional_attributes -> 'import' IS NOT NULL".freeze
  SOURCE_TYPE_SQL = "(messages.content_attributes #>> '{}')::jsonb #>> '{referral,source_type}'".freeze
  STAT_KEYS = %i[ad_messages ad_clicks_created ad_clicks_already ads_created ad_pictures_stored ad_pictures_reused
                 ad_pictures_missing leads_marked ad_failed ad_posts_left_out].freeze

  attr_reader :stats

  # inbox: only the imported messages of this inbox; nil for the whole account.
  # apply: false only counts the messages to handle (ad_messages); nothing is written or downloaded.
  def initialize(account:, inbox: nil, apply: true, logger: Rails.logger)
    @account = account
    @inbox = inbox
    @apply = apply
    @logger = logger
    @stats = STAT_KEYS.index_with(0)
  end

  def perform
    return @stats unless AccountModules.enabled?(@account, 'crm_ads')

    @stats[:ad_posts_left_out] = imported.where("#{SOURCE_TYPE_SQL} = 'post'").count
    # Newest first: the newest picture that still downloads becomes the picture of an ad that has none.
    pending.order(created_at: :desc, id: :desc).each do |message|
      @stats[:ad_messages] += 1
      handle(message) if @apply
    end
    @logger.info("[inbox_history_import] anúncios: #{@stats.to_json}")
    @stats
  end

  private

  def imported
    scope = Message.incoming.with_ad_referral.where(account_id: @account.id).where(IMPORTED_SQL)
    @inbox ? scope.where(inbox_id: @inbox.id) : scope
  end

  def pending
    imported.where("#{SOURCE_TYPE_SQL} IS DISTINCT FROM 'post'")
            .where.not(id: CrmAdClick.where(account_id: @account.id).where.not(message_id: nil).select(:message_id))
  end

  # One message that fails is logged by id and counted; the others go on.
  def handle(message)
    return if message.ad_referral&.dig('source_id').blank?

    track(message)
  rescue StandardError => e
    @stats[:ad_failed] += 1
    @logger.warn("[inbox_history_import] anúncio da mensagem #{message.id} falhou: #{e.class.name}")
  end

  def track(message)
    ads_before = CrmAd.where(account_id: @account.id).count
    Crm::Ads::Tracker.new(message).perform
    @stats[:ads_created] += CrmAd.where(account_id: @account.id).count - ads_before
    click = CrmAdClick.find_by(message_id: message.id)
    @stats[click ? :ad_clicks_created : :ad_clicks_already] += 1
    # The lead first: a picture that fails to be kept (storage) must not cost the lead.
    mark_lead(message, click) if click
    store_picture(message)
  end

  # The copy of the picture, as Messages::AdThumbnailJob keeps it, without saving the message through callbacks.
  def store_picture(message)
    return if message.ad_referral['stored_thumbnail_url'].present?

    url = download_picture(message) || ad_of(message)&.thumbnail_url.presence
    return @stats[:ad_pictures_missing] += 1 if url.nil?

    @stats[message.ad_thumbnail.attached? ? :ad_pictures_stored : :ad_pictures_reused] += 1
    referral = message.ad_referral.merge('stored_thumbnail_url' => url)
    message.update_columns(content_attributes: message.content_attributes.merge('referral' => referral))
  end

  def download_picture(message)
    source = message.ad_thumbnail_source_url
    return if source.blank?

    SafeFetch.fetch(source, max_bytes: Messages::AdThumbnailJob::MAX_BYTES, allowed_content_type_prefixes: ['image/']) do |result|
      attach_picture(message, result)
    end
    message.reload
    url = Rails.application.routes.url_helpers.url_for(message.ad_thumbnail)
    # The ad keeps the first copy it gets; a newer one, from a live message, is never replaced.
    CrmAd.where(account_id: @account.id, source_id: message.ad_referral['source_id'].to_s, thumbnail_url: nil)
         .update_all(thumbnail_url: url, updated_at: Time.current)
    url
  rescue SafeFetch::Error => e
    @logger.info("[inbox_history_import] imagem do anúncio da mensagem #{message.id}: #{e.class.name}")
    nil
  end

  # Blob already marked as analyzed and the attachment inserted directly: no job touches the message afterwards.
  def attach_picture(message, result)
    blob = ActiveStorage::Blob.create_and_upload!(
      io: result.tempfile, filename: "anuncio-#{message.id}", content_type: result.content_type,
      metadata: { 'identified' => true, 'analyzed' => true }
    )
    ActiveStorage::Attachment.insert_all!([{ name: 'ad_thumbnail', record_type: 'Message', record_id: message.id, blob_id: blob.id,
                                             created_at: Time.current }])
  end

  def ad_of(message)
    CrmAd.find_by(account_id: @account.id, source_id: message.ad_referral['source_id'].to_s)
  end

  def mark_lead(message, click)
    return if click.contact_id.nil? || !AccountModules.enabled?(@account, 'crm_leads')
    return if CrmLeadMark.exists?(contact_id: click.contact_id)

    rule = ad_rule
    return if rule.nil?

    attributes = CrmLeadMark.rule_attributes(rule, ad_headline: message.ad_referral['headline'])
    inserted = CrmLeadMark.insert_all(
      [attributes.merge(account_id: @account.id, contact_id: click.contact_id, marked_at: click.clicked_at,
                        status_changed_at: click.clicked_at)],
      unique_by: :contact_id
    )
    @stats[:leads_marked] += inserted.length
  end

  def ad_rule
    return @ad_rule if defined?(@ad_rule)

    @ad_rule = CrmLeadRule.active.where(account_id: @account.id, condition_type: 'whatsapp_ad').order(:id).first
  end
end
# rubocop:enable Rails/SkipsModelValidations
