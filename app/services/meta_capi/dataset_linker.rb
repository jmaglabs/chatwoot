# Links a Meta dataset to the WhatsApp Business Account (WABA) of an inbox:
# GET /{waba}/dataset and, when there is none, POST /{waba}/dataset (Meta
# creates it or returns the existing one). Without this link Meta refuses
# business_messaging events with error subcode 2804132.
class MetaCapi::DatasetLinker
  Outcome = Struct.new(:ok, :dataset_id, :message, keyword_init: true)

  def initialize(connection:, dataset:)
    @connection = connection
    @dataset = dataset
  end

  def perform
    return failure(CrmMetaConnection.error_text(:token_required)) unless @connection.token_configured?

    reason = @dataset.unsupported_reason
    return failure(CrmMetaConnection.error_text("inbox_#{reason}")) if reason

    found = client.get("/#{@dataset.waba_id}/dataset")
    return failure(message_for(found)) unless found.ok

    dataset_id = id_from(found.body)
    unless dataset_id
      created = client.post("/#{@dataset.waba_id}/dataset")
      return failure(message_for(created)) unless created.ok

      dataset_id = id_from(created.body)
    end
    return failure(CrmMetaConnection.error_text(:dataset_not_returned)) if dataset_id.blank?

    @dataset.update!(dataset_id: dataset_id, linked_at: Time.current)
    Outcome.new(ok: true, dataset_id: dataset_id, message: nil)
  end

  private

  def client
    @client ||= MetaCapi::Client.new(@connection.access_token)
  end

  # The documented answers are { "id": "..." } or a list in "data".
  def id_from(body)
    id = body['id'].presence || Array(body['data']).first.try(:[], 'id')
    id.to_s if id.to_s.match?(CrmMetaDataset::META_ID_FORMAT)
  end

  def message_for(result)
    return CrmMetaConnection.error_text(:meta_unreachable) if result.network_error?
    return CrmMetaConnection.error_text(:token_refused) if result.token_refused?

    result.error_message.presence || "HTTP #{result.status}"
  end

  def failure(message)
    Outcome.new(ok: false, dataset_id: nil, message: message)
  end
end
