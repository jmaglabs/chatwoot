class Api::V1::Accounts::Webmail::RemoteFoldersController < Api::V1::Accounts::Webmail::RemoteBaseController
  # Counting takes several seconds, so the page asks for the folders first and
  # then again with counts=true.
  def index
    folder_list.refresh_counts if ActiveModel::Type::Boolean.new.cast(params[:counts])
    render json: { payload: folder_list.rows, meta: { counts_pending: folder_list.counts_pending? } }
  end
end
