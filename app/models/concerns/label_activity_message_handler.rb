module LabelActivityMessageHandler
  extend ActiveSupport::Concern

  private

  def create_label_added(user_name, labels = [])
    create_label_change_activity('added', user_name, labels)
  end

  def create_label_removed(user_name, labels = [])
    create_label_change_activity('removed', user_name, labels)
  end

  def create_label_change_activity(change_type, user_name, labels = [])
    return unless labels.size.positive?

    params = { user_name: user_name, labels: labels.join(', ') }
    content = I18n.t("conversations.activity.labels.#{change_type}", **params)
    return unless content

    # The text is saved in the account language; the key lets each agent read it in their own.
    content_attributes = { activity_translation: { key: "labels.#{change_type}", params: params } }
    ::Conversations::ActivityMessageJob.perform_later(self, activity_message_params(content, content_attributes: content_attributes))
  end
end
