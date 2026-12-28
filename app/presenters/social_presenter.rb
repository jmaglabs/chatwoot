# What the pages "Publicações" and "Biblioteca" show.
class SocialPresenter
  include Rails.application.routes.url_helpers

  THUMBNAIL = 480

  def self.post(post)
    InstagramCommentPresenter.post_payload(post).merge(network: network(post.inbox))
  end

  def self.inbox(inbox)
    { id: inbox.id, name: InstagramCommentPresenter.inbox_name(inbox), username: inbox.channel.comments_api.account_name, network: network(inbox) }
  end

  def self.network(inbox)
    inbox.channel_type == 'Channel::FacebookPage' ? 'facebook' : 'instagram'
  end

  def self.file(file)
    new.file(file)
  end

  def file(file)
    {
      **file.slice(:id, :name, :kind, :byte_size, :width, :height, :duration_ms).symbolize_keys,
      created_at: file.created_at.to_i, created_by: file.created_by&.available_name, collection_ids: file.collection_items.map(&:collection_id),
      url: rails_blob_url(file.file), download_url: rails_blob_url(file.file, disposition: 'attachment'), thumbnail_url: thumbnail_url(file)
    }
  end

  private

  # A video shows its own first frame.
  def thumbnail_url(file)
    rails_representation_url(file.file.representation(resize_to_limit: [THUMBNAIL, THUMBNAIL])) if file.image?
  end
end
