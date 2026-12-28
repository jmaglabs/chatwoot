# A post made here for Instagram and Facebook. Each network is a target, with its own result; the publication is failed when
# any of them did not make it. Social::Publishing::Start sends it, now or at its time.
class SocialPublication < ApplicationRecord
  DRAFT = 'draft'.freeze
  SCHEDULED = 'scheduled'.freeze
  PUBLISHING = 'publishing'.freeze
  PUBLISHED = 'published'.freeze
  FAILED = 'failed'.freeze
  STATUSES = [DRAFT, SCHEDULED, PUBLISHING, PUBLISHED, FAILED].freeze
  # How the photos are cut; the videos go as they are.
  IMAGE_FORMATS = %w[original square portrait].freeze
  MAX_FILES = 10
  # Older than this, a post that missed its time waits for the person to decide.
  LATE_AFTER = 12.hours

  belongs_to :account
  belongs_to :created_by, class_name: 'User', optional: true
  has_many :publication_files, -> { order(:position) }, class_name: 'SocialPublicationFile', foreign_key: :publication_id,
                                                        inverse_of: :publication, dependent: :delete_all
  has_many :files, through: :publication_files
  has_many :targets, -> { order(:id) }, class_name: 'SocialPublicationTarget', foreign_key: :publication_id,
                                        inverse_of: :publication, dependent: :delete_all

  enum :status, STATUSES.index_by(&:itself)

  # The database takes no null character.
  normalizes :caption, :link, with: ->(text) { text.delete("\0") }

  validates :image_format, inclusion: { in: IMAGE_FORMATS, message: ->(*) { I18n.t('social.publications.errors.page_outdated') } }
  validates :request_id, presence: { message: ->(*) { I18n.t('social.publications.errors.page_outdated') } }
  validates_with Social::PublicationRules, on: :sending

  # What is still to go out, or can be sent again, and so needs its files.
  scope :pending, -> { where.not(status: PUBLISHED) }
  scope :due, -> { scheduled.where(scheduled_at: ..Time.current) }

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
