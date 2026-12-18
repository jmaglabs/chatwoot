# A transferred call nobody picked up: the new agent did not answer within the ring time, or accepted but the
# browser never joined. The call goes back to who transferred it, or ends if it was already back.
# `transfer_id` and `state` make a late job of an older transfer do nothing.
class TwilioVoice::TransferTimeoutJob < ApplicationJob
  queue_as :high

  def perform(call_id, transfer_id, state)
    call = TwilioVoiceCall.find_by(id: call_id)
    TwilioVoice::Transfer.new(call).give_back!(transfer_id, state: state) if call
  end
end
