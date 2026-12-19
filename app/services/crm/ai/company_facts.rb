# Company memory for a prompt of the CRM AI: the same for every agent, whatever
# each one may read of the knowledge base.
class Crm::Ai::CompanyFacts
  def initialize(account)
    @account = account
  end

  def items
    @items ||= CrmCompanyMemory.in_use(@account).to_a
  end

  def section
    return if items.empty?

    "## Company memory\nWhat always holds at this company, written or approved by its administrators. Use the facts as true and follow " \
      "the way of speaking. When something above says otherwise, follow what is above.\n#{items.map { |item| "- #{item.content}" }.join("\n")}"
  end
end
