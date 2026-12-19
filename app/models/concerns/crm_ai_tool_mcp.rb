# A CrmAiTool of kind "mcp": a remote MCP server (Crm::AiTools::McpClient). It keeps
# in mcp_tools the tools of the server the administrator allowed, as the server
# described them when they were chosen: [{ name, description, input_schema, read_only }].
# The kind of a tool never changes after it is saved.
module CrmAiToolMcp
  extend ActiveSupport::Concern

  MAX_MCP_TOOLS = 15
  MAX_MCP_DESCRIPTION = 1_000
  MAX_MCP_SCHEMA = 10_000
  # Names of tools of MCP servers (MCP 2025-06-18: 1 to 128 characters).
  MCP_TOOL_NAME = %r{\A[A-Za-z0-9_.\-/]{1,128}\z}

  included do
    validate :kind_kept, on: :update
    validate :mcp_tools_valid, on: %i[create update], if: :mcp?
  end

  def mcp?
    kind == 'mcp'
  end

  # The name the AI calls each allowed tool by: ASCII and unique, like model_tool_name.
  def mcp_model_tool_names
    mcp_tools.each_with_object({}) do |item, names|
      base = "mcp_#{id}_#{slug_of(item['name'])}".first(60).delete_suffix('_')
      name = base
      name = "#{base}_#{names.size + 1}" while names.value?(name)
      names[item['name']] = name
    end
  end

  private

  # A server MCP has its own requests: no method, parameters or body of the administrator.
  def normalize_mcp
    self.http_method = 'POST'
    self.body_template = nil
    self.parameters = []
    self.mcp_tools = normalized_mcp_tools
  end

  # Descriptions too long for the AI are cut; anything else of the server is dropped.
  def normalized_mcp_tools
    Array(mcp_tools).filter_map do |item|
      item = (item.respond_to?(:to_unsafe_h) ? item.to_unsafe_h : item.to_h).deep_stringify_keys
      next if item['name'].blank?

      schema = item['input_schema'].is_a?(Hash) ? item['input_schema'] : {}
      { 'name' => item['name'].to_s.strip, 'description' => item['description'].to_s.squish.first(MAX_MCP_DESCRIPTION).presence,
        'input_schema' => schema.merge('type' => 'object'),
        'read_only' => ActiveModel::Type::Boolean.new.cast(item['read_only']) == true }.compact
    end
  end

  def kind_kept
    errors.add(:kind, self.class.error_text(:kind_change)) if kind_changed?
  end

  def mcp_tools_valid
    return errors.add(:mcp_tools, self.class.error_text(:mcp_tools_blank)) if mcp_tools.empty?
    return errors.add(:mcp_tools, self.class.error_text(:mcp_tools_too_many, max: MAX_MCP_TOOLS)) if mcp_tools.size > MAX_MCP_TOOLS

    names = mcp_tools.pluck('name')
    errors.add(:mcp_tools, self.class.error_text(:mcp_tool_taken)) if names.uniq.size != names.size
    mcp_tools.each { |item| mcp_tool_valid(item) }
  end

  def mcp_tool_valid(item)
    return errors.add(:mcp_tools, self.class.error_text(:mcp_tool_invalid, name: item['name'].first(40))) unless MCP_TOOL_NAME.match?(item['name'])

    properties = item['input_schema']['properties']
    return if (properties.nil? || properties.is_a?(Hash)) && JSON.generate(item['input_schema']).bytesize <= MAX_MCP_SCHEMA

    errors.add(:mcp_tools, self.class.error_text(:mcp_tool_schema, name: item['name']))
  end
end
