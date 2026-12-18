class DataExportPolicy < ApplicationPolicy
  def index?
    ContactPolicy.new(user_context, Contact).export?
  end

  def create?
    index?
  end

  def show?
    record.account_id == account.id && admin_type_or_index?
  end

  def conversations?
    account_user.administrator?
  end

  # Dados de uma pessoa (LGPD): só administrador pede, vê e baixa.
  def person?
    account_user.administrator?
  end

  def preview?
    conversations? && account.feature_enabled?('reports')
  end

  def retry?
    show? && (record.data_type != 'conversations' || account.feature_enabled?('reports'))
  end

  def download?
    show?
  end

  def rerun?
    record.data_type == 'contacts' && show?
  end

  private

  def admin_type_or_index?
    case record.data_type
    when 'conversations' then conversations?
    when 'person' then person?
    else index?
    end
  end

  class Scope < Scope
    def resolve
      types = []
      types << 'contacts' if ContactPolicy.new(user_context, Contact).export?
      types << 'conversations' if DataExportPolicy.new(user_context, DataExport).conversations?
      types << 'person' if DataExportPolicy.new(user_context, DataExport).person?
      scope.where(account_id: account.id, data_type: types)
    end
  end
end
