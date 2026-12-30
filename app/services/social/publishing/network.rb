# What Social::Publishing::Runner asks from each network:
#
#   prepare     # hands over the files, which nobody sees yet; goes on from where it stopped
#   ready?      # whether the network finished with the files
#   publish     # => the id there, or true. The only call that shows something to the public, so it is never repeated blindly
#   find_sent   # after a lost answer: the id, true (it is out, id unknown) or false (surely not out); raises when nobody knows
#   confirmed?  # for what the network still works on after publishing (confirms?), asked every check_again
class Social::Publishing::Network
  TIMEOUT = 60
  # The clocks of the network and ours.
  MARGIN = 2.minutes

  pattr_initialize :target, :runner

  def confirms?
    false
  end

  def check_again
    Social::Publishing::Runner::CHECK_AGAIN
  end

  private

  delegate :publication, :inbox, to: :target
  delegate :keep, to: :runner

  # Each call renews the lock, so nobody else takes the target meanwhile.
  def get(path, query = {})
    keep
    client.get(path, query)
  end

  def post(path, body = {})
    keep
    client.post(path, body)
  end

  def client
    @client ||= Instagram::GraphClient.new(inbox.channel, timeout: TIMEOUT)
  end

  def account_id
    inbox.channel.comments_api.account_id
  end

  def files
    @files ||= publication.publication_files.includes(file: { file_attachment: :blob }).map(&:file)
  end

  def caption
    publication.caption.to_s.strip
  end

  def media_url(file)
    Social::Publishing::MediaUrl.new(file, publication.image_format, instagram: target.instagram?).perform
  end

  # By its text, among the ones that came out since the call. A post without text cannot be told from another.
  def sent_among(posts)
    return if caption.blank?

    posts.find { |post| post[:caption].to_s.strip == caption && post[:posted_at] && Time.zone.parse(post[:posted_at]) >= target.step_at - MARGIN }
         &.fetch(:external_id)
  end
end
