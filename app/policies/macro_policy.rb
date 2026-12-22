class MacroPolicy < ApplicationPolicy
  def index?
    true
  end

  def create?
    true
  end

  def show?
    @record.global? || author?
  end

  def update?
    return @account_user.administrator? if @record.global?

    author?
  end

  def destroy?
    return @account_user.administrator? if @record.global?

    author?
  end

  def execute?
    show? && allows_actions?(@record.actions)
  end

  # A macro does not do for the person what their role does not let them do.
  def allows_actions?(actions)
    Macro.permissions_for(actions).all? { |permission| @account_user.allowed?(permission) }
  end

  private

  def author?
    @record.created_by == @account_user.user
  end
end
