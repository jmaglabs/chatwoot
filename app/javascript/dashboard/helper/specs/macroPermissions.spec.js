import { canRunMacro } from '../macroPermissions';

const macro = (...names) => ({
  actions: names.map(name => ({ action_name: name })),
});
const only =
  (...permissions) =>
  permission =>
    permissions.includes(permission);

describe('canRunMacro', () => {
  it('asks for the permission of every action', () => {
    const both = macro('send_message', 'add_label');

    expect(canRunMacro(both, only('conversation_reply'))).toBe(false);
    expect(
      canRunMacro(both, only('conversation_reply', 'conversation_update'))
    ).toBe(true);
  });

  it('lets anyone run what no permission covers', () => {
    expect(canRunMacro(macro('add_private_note'), only())).toBe(true);
    expect(canRunMacro({}, only())).toBe(true);
  });
});
