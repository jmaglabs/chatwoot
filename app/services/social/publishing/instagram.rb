# https://developers.facebook.com/docs/instagram-platform/content-publishing
# Everything goes through a container, which can be published only once: after a lost answer it tells whether it went out.
class Social::Publishing::Instagram < Social::Publishing::Network
  def prepare
    return if target.container_id
    return create_container(**media(files.first), caption: caption) if files.one?

    files.drop(target.child_ids.size).each do |file|
      keep(child_ids: [*target.child_ids, create(**media(file, 'VIDEO'), is_carousel_item: true)])
    end
  end

  # The carousel itself only after its videos are ready.
  def ready?
    if target.container_id.nil?
      return false unless target.child_ids.all? { |id| finished?(id) }

      create_container(media_type: 'CAROUSEL', children: target.child_ids.join(','), caption: caption)
    end
    finished?(target.container_id)
  end

  # One that is already out is not sent again.
  def publish
    return find_sent if status&.fetch('status_code', nil) == 'PUBLISHED'

    post("#{account_id}/media_publish", creation_id: target.container_id)['id']
  end

  def find_sent
    return false unless status_of(target.container_id)['status_code'] == 'PUBLISHED'

    keep
    sent_among(inbox.channel.comments_api.posts.first) || true
  rescue Instagram::GraphClient::Error
    raise if status.nil?

    true
  end

  private

  attr_reader :status

  def media(file, video_type = 'REELS')
    file.image? ? { image_url: media_url(file) } : { media_type: video_type, video_url: media_url(file) }
  end

  def create(**attributes)
    post("#{account_id}/media", attributes)['id']
  end

  def create_container(**attributes)
    keep(container_id: create(**attributes))
  end

  def status_of(id)
    @status = get(id, fields: 'status_code,status')
  end

  def finished?(id)
    code, text = status_of(id).values_at('status_code', 'status')
    return %w[FINISHED PUBLISHED].include?(code) unless %w[ERROR EXPIRED].include?(code)

    # It does not get better: the next attempt starts with new ones.
    keep(container_id: nil, child_ids: [])
    raise Social::Publishing::Failure.from_status(text, code == 'EXPIRED' ? 'temporary' : 'unknown')
  end
end
