# == Schema Information
#
# Table name: instagram_comment_automations
#
#  id              :bigint           not null, primary key
#  ai_daily_limit  :integer          default(50), not null
#  ai_human_topics :string           default(["complaint", "price", "offense"]), not null, is an Array
#  ai_instructions :text
#  ai_mode         :string(20)       default("off"), not null
#  all_posts       :boolean          default(FALSE), not null
#  direct_buttons  :jsonb            not null
#  direct_text     :text
#  enabled_at      :datetime
#  keywords        :string           default([]), not null, is an Array
#  match_type      :string(20)       not null
#  name            :string(100)      not null
#  once_per_post   :boolean          default(FALSE), not null
#  post_ids        :bigint           default([]), not null, is an Array
#  public_replies  :text             default([]), not null, is an Array
#  created_at      :datetime         not null
#  updated_at      :datetime         not null
#  account_id      :bigint           not null
#  inbox_id        :bigint           not null
#
# Indexes
#
#  index_instagram_comment_automations_on_account_id  (account_id)
#  index_instagram_comment_automations_on_inbox_id    (inbox_id)
#
# Foreign Keys
#
#  fk_rails_...  (account_id => accounts.id) ON DELETE => cascade
#  fk_rails_...  (inbox_id => inboxes.id) ON DELETE => cascade
#

# What Chatwoot answers by itself to who comments on the posts of an Instagram inbox or of a Facebook page: a private
# message, a public reply, or both. It is always created turned off, and only comments made after it is turned on count.
class InstagramCommentAutomation < ApplicationRecord
  logs_activity name: :name, ignore: %i[enabled_at]

  include InstagramCommentAutomationAi

  MATCH_TYPES = %w[any contains exact].freeze
  MAX_KEYWORDS = 30
  MAX_KEYWORD_LENGTH = 60
  MAX_PUBLIC_REPLIES = 5
  MAX_PUBLIC_REPLY_LENGTH = 1000
  # https://developers.facebook.com/docs/messenger-platform/instagram/features/button-template
  MAX_BUTTONS = 3
  MAX_BUTTON_TITLE = 20
  MAX_TEXT_WITH_BUTTONS = 640
  USERNAME_PLACEHOLDER = '{usuario}'.freeze
  LONGEST_USERNAME = 'x' * 30

  belongs_to :account
  belongs_to :inbox
  has_many :runs, class_name: 'InstagramCommentAutomationRun', foreign_key: :automation_id, inverse_of: :automation, dependent: :delete_all

  before_validation :clean_choices, :clean_values

  validates :name, presence: true, length: { maximum: 100 }
  validates :match_type, inclusion: { in: MATCH_TYPES }
  validate :posts_valid
  validate :keywords_valid
  validate :public_replies_valid
  validate :buttons_valid
  validate :direct_valid

  scope :enabled, -> { where.not(enabled_at: nil) }

  # The only one that may answer the comment: one made for the post before one for every post, a keyword before any
  # comment, and then the oldest.
  def self.for(comment)
    enabled.where(inbox_id: comment.inbox_id).select { |automation| automation.answers?(comment) }.min_by do |automation|
      [automation.all_posts ? 1 : 0, automation.match_type == 'any' ? 1 : 0, automation.id]
    end
  end

  # Emojis stay, because people do comment only "🔥".
  def self.normalize(text)
    text.to_s.unicode_normalize(:nfd).gsub(/\p{Mn}/, '').downcase.squish
  end

  def answers?(comment)
    return false if comment.commented_at < enabled_at || (comment.live && !answers_live?)

    (all_posts || post_ids.include?(comment.instagram_post_id)) && matches?(comment.text)
  end

  # Who already got it does not get it again. What failed does not count.
  def already_answered?(comment)
    previous = runs.not_failed.where(person_external_id: comment.from_external_id)
    return previous.exists? unless once_per_post

    previous.joins(:instagram_comment).exists?(instagram_comments: { instagram_post_id: comment.instagram_post_id })
  end

  # The username of Instagram, or the first name of who commented on Facebook.
  def fill(text, username)
    text.gsub(USERNAME_PLACEHOLDER) { username.split.first.to_s.first(LONGEST_USERNAME.length) }
  end

  private

  # A live takes no public reply: only the direct goes, and the AI has nothing to write.
  def answers_live?
    direct_text.present? && !ai?
  end

  def matches?(text)
    return true if match_type == 'any'

    text = self.class.normalize(text)
    words = keywords.map { |keyword| self.class.normalize(keyword) }
    return words.any? { |word| Crm::Followups::KeywordClassifier.match?(text, word) } if match_type == 'contains'

    words.any? { |word| without_punctuation(text) == without_punctuation(word) }
  end

  # "Quero!!" is "quero"; "!" alone stays.
  def without_punctuation(text)
    text.gsub(/\A[[:punct:]\s]+|[[:punct:]\s]+\z/, '').presence || text
  end

  def clean_choices
    self.all_posts = all_posts.present?
    self.once_per_post = once_per_post.present?
  end

  def clean_values
    self.name = name.to_s.squish
    self.post_ids = all_posts ? [] : post_ids.compact.uniq
    self.keywords = match_type == 'any' ? [] : keywords.compact_blank.map(&:squish).uniq { |word| self.class.normalize(word) }
    self.public_replies = public_replies.compact_blank.map(&:strip).uniq
    clean_direct
  end

  def clean_direct
    self.direct_text = direct_text.to_s.strip.presence
    self.direct_buttons = Array(direct_buttons).map { |button| { 'title' => button['title'].to_s.squish, 'url' => button['url'].to_s.strip } }
  end

  def posts_valid
    return if all_posts
    return refuse(:posts_blank) if post_ids.empty?

    refuse(:posts_unknown) unless InstagramPost.where(inbox_id: inbox_id, id: post_ids).count == post_ids.size
  end

  def keywords_valid
    return if match_type == 'any'

    refuse(:keywords_blank) if keywords.empty?
    refuse(:keywords_too_many, count: MAX_KEYWORDS) if keywords.size > MAX_KEYWORDS
    refuse(:keyword_too_long, count: MAX_KEYWORD_LENGTH) if keywords.any? { |keyword| keyword.length > MAX_KEYWORD_LENGTH }
  end

  def public_replies_valid
    refuse(:replies_too_many, count: MAX_PUBLIC_REPLIES) if public_replies.size > MAX_PUBLIC_REPLIES
    refuse(:reply_too_long, count: MAX_PUBLIC_REPLY_LENGTH) if public_replies.any? { |reply| reply.length > MAX_PUBLIC_REPLY_LENGTH }
  end

  def buttons_valid
    refuse(:buttons_too_many, count: MAX_BUTTONS) if direct_buttons.size > MAX_BUTTONS
    refuse(:button_title, count: MAX_BUTTON_TITLE) unless direct_buttons.all? { |button| button['title'].length.between?(1, MAX_BUTTON_TITLE) }
    refuse(:button_url) unless direct_buttons.all? { |button| link?(button['url']) }
  end

  def link?(url)
    uri = URI.parse(url)
    uri.is_a?(URI::HTTP) && uri.host.present?
  rescue URI::InvalidURIError
    false
  end

  # Measured with the longest username, and also as the plain text it becomes when Instagram refuses the buttons.
  def direct_valid
    return direct_missing if direct_text.nil?

    text = fill(direct_text, LONGEST_USERNAME)
    plain_text = Instagram::Comments::PrivateReplyService.plain_text(text, direct_buttons)
    too_long = plain_text.bytesize > Instagram::Comments::PrivateReplyService::MAX_BYTES
    refuse(:direct_too_long) if too_long || (direct_buttons.any? && text.length > MAX_TEXT_WITH_BUTTONS)
  end

  def direct_missing
    return refuse(:nothing_to_send) if public_replies.empty? && !ai?

    refuse(:buttons_without_text) if direct_buttons.any?
  end

  def refuse(reason, **)
    errors.add(:base, I18n.t("instagram_comments.automations.invalid.#{reason}", **))
  end
end
