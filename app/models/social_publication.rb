# A post or a story made here for Instagram, Facebook and Google Business (which takes no story). Each network is a target, with
# its own result; the publication is failed when any of them did not make it. Social::Publishing::Start sends it, now or at its time.
class SocialPublication < ApplicationRecord
  logs_activity only: %i[caption link scheduled_at mentions google_post], on: %i[update destroy]

  DRAFT = 'draft'.freeze
  SCHEDULED = 'scheduled'.freeze
  PUBLISHING = 'publishing'.freeze
  PUBLISHED = 'published'.freeze
  FAILED = 'failed'.freeze
  STATUSES = [DRAFT, SCHEDULED, PUBLISHING, PUBLISHED, FAILED].freeze
  POST = 'post'.freeze
  STORY = 'story'.freeze
  # How the photos are cut; the videos go as they are. In a story, the whole photo with bars around it, or filling the screen.
  IMAGE_FORMATS = %w[original square portrait].freeze
  STORY_FORMATS = %w[whole fill].freeze
  MAX_FILES = 10
  # Older than this, a post that missed its time waits for the person to decide.
  LATE_AFTER = 12.hours
  MAX_MENTIONS = 20
  USERNAME = /\A[A-Za-z0-9._]{1,30}\z/

  belongs_to :account
  belongs_to :created_by, class_name: 'User', optional: true
  # The rule that made an automatic story.
  belongs_to :story_rule, class_name: 'SocialStoryRule', optional: true, inverse_of: :publications
  has_many :publication_files, -> { order(:position) }, class_name: 'SocialPublicationFile', foreign_key: :publication_id,
                                                        inverse_of: :publication, dependent: :delete_all
  has_many :files, through: :publication_files
  has_many :targets, -> { order(:id) }, class_name: 'SocialPublicationTarget', foreign_key: :publication_id,
                                        inverse_of: :publication, dependent: :delete_all

  enum :status, STATUSES.index_by(&:itself)
  enum :kind, { post: POST, story: STORY }

  # The database takes no null character.
  normalizes :caption, :link, with: ->(text) { text.delete("\0") }
  normalizes :mentions, with: ->(names) { clean_mentions(names) }
  normalizes :google_post, with: ->(values) { Social::GooglePost.clean(values) }

  validates :image_format, inclusion: { in: ->(publication) { publication.story? ? STORY_FORMATS : IMAGE_FORMATS },
                                        message: ->(*) { I18n.t('social.publications.errors.page_outdated') } }
  validates :request_id, presence: { message: ->(*) { I18n.t('social.publications.errors.page_outdated') } }
  validates_with Social::PublicationRules, on: :sending

  # What is still to go out, or can be sent again, and so needs its files.
  scope :pending, -> { where.not(status: PUBLISHED) }
  scope :with_target, ->(targets) { where(id: targets.select(:publication_id)) }
  scope :due, -> { scheduled.where(scheduled_at: ..Time.current) }

  # The people an Instagram story mentions: "@loja" => "loja". What cannot be a username is left out.
  def self.clean_mentions(names)
    Array(names).map { |name| name.to_s.strip.delete_prefix('@') }.grep(USERNAME).uniq(&:downcase).first(MAX_MENTIONS)
  end

  # What went out, or may have, stays as it was sent.
  def editable?
    draft? || scheduled? || (failed? && targets.none?(&:maybe_sent?))
  end

  def deletable?
    draft? || scheduled? || failed?
  end

  # Once every network has its result. True when it just failed.
  def settle!
    with_lock do
      results = targets.reload.map(&:status)
      next false if !publishing? || results.include?(SocialPublicationTarget::PUBLISHING)

      published = results.any? && results.all?(SocialPublicationTarget::PUBLISHED)
      update!(status: published ? PUBLISHED : FAILED)
      !published
    end
  end
end
