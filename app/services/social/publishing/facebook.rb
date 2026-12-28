# https://developers.facebook.com/docs/graph-api/reference/page/feed
# https://developers.facebook.com/docs/graph-api/reference/page/videos
# Here nothing stops a second post, so after a lost answer it looks among the last ones of the page.
class Social::Publishing::Facebook < Social::Publishing::Network
  # The photos go first, hidden; the post shows them all.
  def prepare
    return if video?

    files.drop(target.child_ids.size).each do |file|
      keep(child_ids: [*target.child_ids, post("#{account_id}/photos", url: media_url(file), published: false)['id']])
    end
  end

  def ready?
    true
  end

  def publish
    return post("#{account_id}/videos", file_url: media_url(files.first), description: caption)['id'] if video?

    photos = target.child_ids.map { |id| { media_fbid: id } }
    post("#{account_id}/feed", { message: caption, link: publication.link, attached_media: photos }.compact_blank)['id']
  end

  def find_sent
    keep
    sent_among(video? ? videos : inbox.channel.comments_api.posts.first) || raise(Social::Publishing::Failure, 'unconfirmed')
  end

  # It takes the video first and works on it later.
  def confirms?
    video?
  end

  def confirmed?
    status = get(target.external_id, fields: 'status')['status'].to_h
    raise Social::Publishing::Failure.new('video_refused', status.to_json) if status['video_status'] == 'error'

    status['video_status'] == 'ready'
  end

  private

  def video?
    files.one? && !files.first.image?
  end

  def videos
    client.get("#{account_id}/videos", fields: 'id,description,created_time', limit: 10)['data'].to_a
          .map { |video| { external_id: video['id'], caption: video['description'], posted_at: video['created_time'] } }
  end
end
