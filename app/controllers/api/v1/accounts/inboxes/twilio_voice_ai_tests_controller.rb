# "Testar no navegador" of the "Atendimento por voz com IA" of a "Ligação (Twilio)" inbox (TwilioVoice::Ai::BrowserTest).
# Administrators only.
#
#   POST create  short-lived OpenAI secret for one test (422 with the reason when the AI cannot answer)
#   POST finish  { test_token, usage: { responses: [...], transcriptions: [...] } }: saves the cost of the test once
class Api::V1::Accounts::Inboxes::TwilioVoiceAiTestsController < Api::V1::Accounts::BaseController
  before_action :fetch_inbox

  def create
    render json: TwilioVoice::Ai::BrowserTest.new(@channel).start!
  rescue TwilioVoice::Ai::BrowserTest::Error => e
    render json: { error: e.message }, status: :unprocessable_entity
  end

  def finish
    saved = TwilioVoice::Ai::BrowserTest.finish!(@channel, params[:test_token], usage_params)
    render json: { saved: saved }
  end

  private

  def fetch_inbox
    @inbox = Current.account.inboxes.find(params[:inbox_id])
    authorize @inbox, :update?
    @channel = @inbox.channel
    return if @channel.is_a?(Channel::TwilioVoice)

    render json: { error: 'twilio_voice_required' }, status: :unprocessable_entity
  end

  def usage_params
    usage = params.fetch(:usage, {})
    usage = usage.respond_to?(:to_unsafe_h) ? usage.to_unsafe_h : {}
    usage.slice('responses', 'transcriptions')
  end
end
