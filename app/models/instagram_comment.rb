# == Schema Information
#
# Table name: instagram_comments
#
#  id                 :bigint           not null, primary key
#  ad_title           :string
#  answered_at        :datetime
#  commented_at       :datetime         not null
#  deleted_at         :datetime
#  from_me            :boolean          default(FALSE), not null
#  hidden             :boolean          default(FALSE), not null
#  last_activity_at   :datetime         not null
#  like_count         :integer          default(0), not null
#  live               :boolean          default(FALSE), not null
#  permalink          :text
#  private_replied_at :datetime
#  text               :text
#  username           :string
#  created_at         :datetime         not null
#  updated_at         :datetime         not null
#  account_id         :bigint           not null
#  ad_external_id     :string
#  conversation_id    :bigint
#  external_id        :string           not null
#  from_external_id   :string
#  inbox_id           :bigint           not null
#  instagram_post_id  :bigint           not null
#  parent_external_id :string
#  user_id            :bigint
#
# Indexes
#
#  index_instagram_comments_awaiting_reply                      (inbox_id,instagram_post_id) WHERE ((NOT from_me) AND (answered_at IS NULL))
#  index_instagram_comments_on_account_id                       (account_id)
#  index_instagram_comments_on_conversation_id                  (conversation_id)
#  index_instagram_comments_on_inbox_id_and_external_id         (inbox_id,external_id) UNIQUE
#  index_instagram_comments_on_inbox_id_and_parent_external_id  (inbox_id,parent_external_id)
#  index_instagram_comments_on_instagram_post_id                (instagram_post_id)
#  index_instagram_comments_on_threads                          (inbox_id,last_activity_at) WHERE (parent_external_id IS NULL)
#  index_instagram_comments_on_user_id                          (user_id)
#
# Foreign Keys
#
#  fk_rails_...  (account_id => accounts.id) ON DELETE => cascade
#  fk_rails_...  (conversation_id => conversations.id) ON DELETE => nullify
#  fk_rails_...  (inbox_id => inboxes.id) ON DELETE => cascade
#  fk_rails_...  (instagram_post_id => instagram_posts.id) ON DELETE => cascade
#  fk_rails_...  (user_id => users.id) ON DELETE => nullify
#

# A comment on a post of an Instagram inbox or of a Facebook page, or a reply to one. There is a single level of replies: a
# thread is the comment made on the post (parent_external_id nil) and everything that replies to it.
class InstagramComment < ApplicationRecord
  CABLE_EVENT = 'instagram_comments.updated'.freeze
  PRIVATE_REPLY_WINDOW = 7.days
  # Takes the place of the id of who wrote it (Lgpd::ContactAnonymizer).
  ANONYMIZED_PREFIX = 'lgpd-'.freeze

  belongs_to :account
  belongs_to :inbox
  belongs_to :instagram_post
  # Who wrote it, when it was written from here.
  belongs_to :user, optional: true
  # The conversation of its private reply.
  belongs_to :conversation, optional: true
  has_one :automation_run, class_name: 'InstagramCommentAutomationRun', dependent: :delete

  # ai_note while "Responder todos com IA" writes; left this way by a job cut short, after a while.
  AI_WORKING = 'working'.freeze
  AI_WORKING_TIMEOUT = 15.minutes

  validates :external_id, presence: true, uniqueness: { scope: :inbox_id }

  before_validation -> { self.last_activity_at ||= commented_at }

  scope :kept, -> { where(deleted_at: nil) }
  scope :top_level, -> { where(parent_external_id: nil) }
  scope :in_thread, ->(root_id) { where(external_id: root_id).or(where(parent_external_id: root_id)) }
  scope :on_instagram, -> { where(inbox_id: Inbox.where(channel_type: 'Channel::Instagram').select(:id)) }
  scope :awaiting_reply, -> { kept.where(from_me: false, hidden: false, answered_at: nil) }
  # Waiting for a person: the AI (of "Responder todos com IA" or of an automation) left it to the team.
  scope :needs_person, -> { awaiting_reply.where(left_to_person) }

  # What tells, among the comments that wait, the ones of `needs_person`: as a condition, for who counts them next to
  # the others in one reading. The automation is asked per comment, which stays quick however many runs there are.
  def self.left_to_person
    run = InstagramCommentAutomationRun.left_for_team.where('instagram_comment_automation_runs.instagram_comment_id = instagram_comments.id')
    sanitize_sql_array(
      ['((instagram_comments.ai_note IS NOT NULL AND (instagram_comments.ai_note <> ? OR instagram_comments.ai_tried_at < ?)) OR EXISTS (?))',
       AI_WORKING, AI_WORKING_TIMEOUT.ago, run.select('1')]
    )
  end

  # The threads with at least one comment of the given relation.
  def self.threads_with(comments)
    parents = comments.where.not(parent_external_id: nil).select(:parent_external_id)
    top_level.where(id: comments.select(:id)).or(top_level.where(external_id: parents))
  end

  # What the person wrote: known by the id in the direct, by the name of the profile or by the private reply they got.
  # On Facebook the name says nothing: many people have the same one.
  def self.of_contact(contact)
    linked_to(contact).or(on_instagram.where(account_id: contact.account_id, from_me: false, username: usernames_of(contact)))
  end

  def self.linked_to(contact)
    comments = where(account_id: contact.account_id, from_me: false)
    comments.where(from_external_id: contact.contact_inboxes.select(:source_id))
            .or(comments.where(conversation_id: contact.conversations.select(:id)))
  end
  private_class_method :linked_to

  # The name in the profile, which may be missing, and the ones the person had when they commented.
  def self.usernames_of(contact)
    attributes = contact.additional_attributes.to_h
    # The contacts API takes any shape here.
    profiles = attributes['social_profiles']
    commented_as = linked_to(contact).on_instagram.distinct.pluck(:username)
    [attributes['social_instagram_user_name'], (profiles['instagram'] if profiles.is_a?(Hash)), *commented_as]
      .compact_blank.map { |username| username.to_s.delete_prefix('@').downcase }.uniq
  end

  # Tells the page to read again; the comments themselves go only through the API, which checks who may see them.
  def self.broadcast(inbox, post_id)
    tokens = (inbox.members.pluck(:pubsub_token) + inbox.account.administrators.pluck(:pubsub_token)).compact.uniq
    return if tokens.empty?

    ActionCableBroadcastJob.perform_later(tokens, CABLE_EVENT, { account_id: inbox.account_id, inbox_id: inbox.id, post_id: post_id })
  end

  def thread_external_id
    parent_external_id || external_id
  end

  # Facebook does not tell where the person who commented is.
  def profile_url
    "https://www.instagram.com/#{username}/" if username.present? && inbox.instagram_direct?
  end

  # Where the person reads it on Facebook, with the name of who wrote it, which the network may not tell here. The link it
  # gave or, for a comment not read again since we keep it, the same one built from the link of its post.
  def facebook_url
    return if !inbox.facebook? || anonymized?

    permalink.presence || permalink_from_post
  end

  def unnamed_by_facebook?
    inbox.facebook? && username.blank? && !anonymized?
  end

  def anonymized?
    from_external_id.to_s.start_with?(ANONYMIZED_PREFIX)
  end

  # What the team can still do with it.
  def possible_actions
    { reply: repliable?, private_reply: private_repliable?, hide: hideable?, delete: deleted_at.nil? && !live }
  end

  def awaiting_reply?
    !from_me && !hidden && answered_at.nil? && deleted_at.nil?
  end

  # Why "Responder todos com IA" left it for a person, or nil.
  def ai_note_for_team
    return ai_note unless ai_note == AI_WORKING

    'interrupted' if ai_tried_at < AI_WORKING_TIMEOUT.ago
  end

  # Instagram takes no public reply to a comment of a live or to a hidden one.
  def repliable?
    deleted_at.nil? && !live && !hidden
  end

  # One private reply per comment, up to 7 days after it.
  def private_repliable?
    deleted_at.nil? && !from_me && !anonymized? && private_replied_at.nil? && commented_at > PRIVATE_REPLY_WINDOW.ago
  end

  # Instagram always shows the comments of the account itself.
  def hideable?
    deleted_at.nil? && !live && !from_me
  end

  private

  # The ids come as "<post>_<comment>"; the link of a reply names the comment of the thread too.
  def permalink_from_post
    post = instagram_post.permalink
    return unless post&.start_with?('https://')

    comment_id, reply_id = [parent_external_id, external_id].compact.map { |id| id.split('_').last }
    "#{post}#{post.include?('?') ? '&' : '?'}#{{ comment_id: comment_id, reply_comment_id: reply_id }.compact.to_query}"
  end
end
