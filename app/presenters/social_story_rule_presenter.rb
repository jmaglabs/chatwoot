# The automatic stories, for the page "Stories".
class SocialStoryRulePresenter
  RULE = [:account, :created_by, :collection, {
    file: [:created_by, :collection_items, { file_attachment: { blob: :variant_records } }],
    inboxes: [:channel, { account: :facebook_pages }]
  }].freeze

  # One time of a rule, and what came of it. hidden: it went to a network the person does not work with.
  def self.slot(slot, hidden: false)
    {
      id: slot.id, runs_at: slot.runs_at.to_i,
      error: (slot.error_detail.presence || I18n.t("social.stories.slot_errors.#{slot.error_kind}") if slot.error_kind),
      hidden: hidden.present?, publication: (SocialPresenter.publication(slot.publication) if slot.publication && !hidden)
    }
  end

  # rules: all the ones that will be shown, so their counts are read at once.
  pattr_initialize :rules

  def rule(rule)
    {
      **rule.slice(:id, :name, :active, :image_format, :mentions, :weekdays, :times).symbolize_keys,
      created_by: rule.created_by&.available_name, next_at: rule.next_time&.to_i,
      inboxes: rule.inboxes.map { |inbox| SocialPresenter.inbox(inbox) },
      file: rule.file && SocialPresenter.file(rule.file),
      collection: rule.collection && { id: rule.collection_id, name: rule.collection.name, files_count: files_counts.fetch(rule.collection_id, 0) }
    }
  end

  private

  def files_counts
    @files_counts ||= SocialMediaCollectionItem.where(collection_id: rules.filter_map(&:collection_id)).group(:collection_id).count
  end
end
