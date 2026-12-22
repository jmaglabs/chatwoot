class Api::V1::Accounts::Webmail::ComposeController < Api::V1::Accounts::Webmail::BaseController
  before_action -> { require_permission!('conversation_reply') }

  def create
    return render_webmail_error(:missing_inbox) if params[:inbox_id].blank?

    conversation = ::Webmail::ComposeService.new(
      access: webmail_access, inbox: selected_inbox, params: compose_params, draft: draft
    ).perform
    render json: { id: conversation.display_id }
  rescue ::Webmail::ComposeService::InvalidMessage => e
    render json: { error: e.message }, status: :unprocessable_content
  end

  private

  def draft
    return if params[:draft_id].blank?

    user_drafts.find(params[:draft_id])
  end

  def compose_params
    params.permit(:subject, :content, :to_emails, :cc_emails, :bcc_emails,
                  to_emails: [], cc_emails: [], bcc_emails: [], attachments: [])
  end
end
