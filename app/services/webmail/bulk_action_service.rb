# Applies one mailbox action to a set of threads the user can access.
# Read/unread reuse Chatwoot's last-seen timestamps, archive/unarchive reuse the
# conversation status, labels reuse conversation labels and spam/trash only
# store a mailbox state (nothing is deleted).
class Webmail::BulkActionService
  HANDLERS = {
    'read' => :update_read_state, 'unread' => :update_read_state,
    'star' => :star, 'unstar' => :unstar,
    'archive' => :archive, 'unarchive' => :unarchive,
    'trash' => :move_to_folder, 'spam' => :move_to_folder,
    'restore' => :leave_folder, 'not_spam' => :leave_folder,
    'add_labels' => :update_labels, 'remove_labels' => :update_labels
  }.freeze
  ACTIONS = HANDLERS.keys.freeze
  LABEL_ACTIONS = %w[add_labels remove_labels].freeze
  MAX_THREADS = 100

  class InvalidAction < StandardError; end
  class InvalidLabels < StandardError; end

  attr_reader :access, :action, :labels

  def initialize(access:, ids:, action:, labels: [])
    @access = access
    @ids = Array(ids).map(&:to_i).select(&:positive?).uniq.first(MAX_THREADS)
    @action = action.to_s
    @labels = Array(labels).map { |label| label.to_s.strip.downcase }.compact_blank.uniq
    raise InvalidAction, @action unless ACTIONS.include?(@action)
  end

  def perform
    validate_labels! if LABEL_ACTIONS.include?(action)
    return 0 if conversations.empty?

    ActiveRecord::Base.transaction { conversations.each { |conversation| apply(conversation) } }
    ::Conversations::UnreadCounts::FilteredCountInvalidator.new(account).conversation_changed! if %w[read unread].include?(action)
    conversations.size
  end

  private

  def account
    access.account
  end

  def user
    access.user
  end

  def conversations
    @conversations ||= access.conversations.where(display_id: @ids).to_a
  end

  def apply(conversation)
    send(HANDLERS.fetch(action), conversation)
  end

  def star(conversation)
    MailboxStar.find_or_create_by!(account_id: account.id, user_id: user.id, conversation_id: conversation.id)
  rescue ActiveRecord::RecordNotUnique
    nil
  end

  def unstar(conversation)
    MailboxStar.where(user_id: user.id, conversation_id: conversation.id).delete_all
  end

  # Archive is Chatwoot's "resolve"; moving back to Entrada reopens the thread.
  def archive(conversation)
    conversation.update!(status: :resolved) unless conversation.resolved?
  end

  def unarchive(conversation)
    conversation.update!(status: :open) if conversation.resolved?
  end

  def move_to_folder(conversation)
    MailboxThreadState.move!(conversation: conversation, folder: action, user: user)
  end

  # "Restaurar" only leaves Lixeira and "Não é spam" only leaves Spam.
  def leave_folder(conversation)
    folder = action == 'restore' ? 'trash' : 'spam'
    MailboxThreadState.where(conversation_id: conversation.id, folder: folder).delete_all
  end

  def update_labels(conversation)
    current = conversation.label_list.to_a
    updated = action == 'add_labels' ? (current + labels).uniq : current - labels
    conversation.update_labels(updated) unless updated.sort == current.sort
  end

  # Mirrors ConversationsController#update_last_seen and #unread.
  def update_read_state(conversation)
    if action == 'read'
      ::Notification::MarkConversationReadService.new(user: user, account: account, conversation: conversation).perform
      write_last_seen(conversation, Time.current, conversation.assignee_id == user.id)
    else
      last_incoming = conversation.messages.incoming.reorder(created_at: :desc).first
      write_last_seen(conversation, last_incoming && (last_incoming.created_at - 1.second), true)
    end
  end

  def write_last_seen(conversation, last_seen_at, update_assignee)
    updates = { agent_last_seen_at: last_seen_at }
    updates[:assignee_last_seen_at] = last_seen_at if update_assignee
    # rubocop:disable Rails/SkipsModelValidations
    conversation.update_columns(updates)
    # rubocop:enable Rails/SkipsModelValidations
    ::Conversations::UnreadCounts::Notifier.new(conversation).perform
  end

  def validate_labels!
    raise InvalidLabels if labels.empty?
    raise InvalidLabels unless (labels - account.labels.where(title: labels).pluck(:title)).empty?
  end
end
