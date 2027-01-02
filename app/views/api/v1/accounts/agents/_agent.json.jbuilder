json.partial! 'api/v1/models/agent', formats: [:json], resource: agent
# The systems the person opens in this account (AccountSystems): an administrator has all of them.
json.systems agent.current_account_user&.open_systems || []
