# https://developers.facebook.com/docs/page-stories-api
# The file goes first, hidden: child_ids keeps its id.
class Social::Publishing::FacebookStory < Social::Publishing::Network
  REFUSED = %w[error expired].freeze

  def prepare
    return if target.child_ids.any?
    return keep(child_ids: [post("#{account_id}/photos", url: media_url(file), published: false)['id']]) if file.image?

    video = post("#{account_id}/video_stories", upload_phase: 'start')
    keep
    client.upload(video['upload_url'], media_url(file))
    keep(child_ids: [video['video_id']])
  end

  def ready?
    file.image? || phase('uploading_phase') == 'complete'
  end

  def publish
    answer = if file.image?
               post("#{account_id}/photo_stories", photo_id: file_id)
             else
               post("#{account_id}/video_stories", upload_phase: 'finish', video_id: file_id)
             end
    answer['post_id'].presence&.to_s || answer['success'].presence
  end

  # A video tells whether it went out. A photo is looked for among the stories of the page.
  def find_sent
    found = file.image? ? photo_story : video_out?
    return found if found
    return false if !file.image? && phase('publishing_phase') == 'not_started'

    raise Social::Publishing::Failure, 'unconfirmed'
  end

  # It takes the video first and works on it later.
  def confirms?
    !file.image?
  end

  def confirmed?
    video_out?
  end

  private

  def file
    files.first
  end

  def file_id
    target.child_ids.first
  end

  def photo_story
    stories = get("#{account_id}/stories", since: (target.step_at - MARGIN).to_i)['data'].to_a
    stories.find { |story| story['media_id'].to_s == file_id }&.fetch('post_id')&.to_s
  end

  def video_out?
    phase('publishing_phase') == 'complete' || status.dig('publishing_phase', 'publish_status') == 'published'
  end

  def phase(name)
    status.dig(name, 'status')
  end

  def status
    @status ||= get(file_id, fields: 'status')['status'].to_h.tap { |answer| refuse(answer) if REFUSED.include?(answer['video_status']) }
  end

  def refuse(answer)
    raise Social::Publishing::Failure.new('video_refused', answer.to_json)
  end
end
