# What the pages "Publicações" and "Biblioteca" show.
class SocialPresenter
  include Rails.application.routes.url_helpers

  THUMBNAIL = 480
  PUBLICATION = [:created_by, :story_rule, { files: [:created_by, :collection_items, { file_attachment: { blob: :variant_records } }],
                                             targets: { google_business_profile: :google_business_connection,
                                                        inbox: { channel: {}, account: :facebook_pages } } }].freeze

  def self.post(post)
    InstagramCommentPresenter.post_payload(post).merge(network: network(post.inbox))
  end

  def self.inbox(inbox)
    InstagramCommentPresenter.inbox(inbox).merge(network: network(inbox))
  end

  def self.network(inbox)
    inbox.channel_type == 'Channel::FacebookPage' ? 'facebook' : 'instagram'
  end

  # A Google Business profile, with the same names as an inbox.
  def self.google_profile(profile)
    { id: profile.id, name: profile.title, username: nil, account: profile.title, label: "Google (#{profile.title})", network: 'google' }
  end

  # Where a target goes.
  def self.place(target)
    target.google? ? google_profile(target.google_business_profile) : inbox(target.inbox)
  end

  # { kind:, title:, help: } of a target that did not go out. Google has texts of its own for some of them.
  def self.failure(target)
    title, help = %w[title help].map do |text|
      common = :"social.publications.failures.#{target.error_kind}.#{text}"
      target.google? ? I18n.t("social.publications.google_failures.#{target.error_kind}.#{text}", default: common) : I18n.t(common)
    end
    { kind: target.error_kind, title: title, help: help }
  end

  def self.timezone(account)
    ActiveSupport::TimeZone[CrmGoal.timezone_for(account)]
  end

  # '2026-12' => all of it, in the timezone of the account; nil when there is no such month.
  def self.month(account, text)
    year, number = text.to_s.match(/\A(\d{4})-(\d{2})\z/)&.captures&.map(&:to_i)
    timezone(account).local(year, number).all_month if year && number.between?(1, 12)
  end

  # A publication, in the list of where a file was used.
  def self.use(publication)
    {
      **publication.slice(:id, :kind, :caption, :status).symbolize_keys,
      **times(publication),
      networks: publication.targets.map(&:network).uniq
    }
  end

  def self.times(publication)
    { scheduled_at: publication.scheduled_at&.to_i, published_at: publication.targets.filter_map(&:published_at).min&.to_i }
  end

  def self.publication(publication)
    new.publication(publication)
  end

  def self.file(file)
    new.file(file)
  end

  def publication(publication)
    {
      **publication.slice(:id, :kind, :caption, :link, :image_format, :mentions, :google_post, :status).symbolize_keys,
      **self.class.times(publication),
      updated_at: publication.updated_at.to_i, created_by: publication.created_by&.available_name,
      editable: publication.editable?, story_rule: publication.story_rule&.slice(:id, :name),
      files: publication.files.map { |file| file(file) },
      targets: publication.targets.map { |target| target(target) }
    }
  end

  def file(file)
    {
      **file.slice(:id, :name, :kind, :byte_size, :width, :height, :duration_ms).symbolize_keys,
      created_at: file.created_at.to_i, created_by: file.created_by&.available_name, collection_ids: file.collection_items.map(&:collection_id),
      url: rails_blob_url(file.file), download_url: rails_blob_url(file.file, disposition: 'attachment'), thumbnail_url: thumbnail_url(file)
    }
  end

  private

  def target(target)
    {
      **target.slice(:id, :inbox_id, :status, :permalink).symbolize_keys, **self.class.place(target).except(:id),
      google_profile_id: target.google_business_profile_id,
      published_at: target.published_at&.to_i, error: (self.class.failure(target) if target.error_kind)
    }
  end

  # A video shows its own first frame.
  def thumbnail_url(file)
    rails_representation_url(file.file.representation(resize_to_limit: [THUMBNAIL, THUMBNAIL])) if file.image?
  end
end
