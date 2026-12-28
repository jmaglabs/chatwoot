# `download=1` in the recording of a call: the file as an attachment, only for administrators of the account.
# Without it, whoever has `call_recording` listens. The browser that plays the audio receives it anyway,
# so this controls who has the option to download, it does not prevent a copy.
module CallRecordingDownload
  private

  def download_recording?
    ActiveModel::Type::Boolean.new.cast(params[:download]).present?
  end

  def ensure_can_download_recording
    raise Pundit::NotAuthorizedError if download_recording? && !Current.account_user&.administrator?
  end

  # The name has the number and the day of the call, never the customer's name or phone.
  def send_recording(data, type:, extension:, part: nil)
    name = ["call-#{@call.display_id}", @call.created_at.to_date.iso8601, part && "part-#{part}"].compact.join('-')
    response.headers['Cache-Control'] = 'private, no-store'
    send_data data, type: type, disposition: download_recording? ? 'attachment' : 'inline', filename: "#{name}.#{extension}"
  end
end
