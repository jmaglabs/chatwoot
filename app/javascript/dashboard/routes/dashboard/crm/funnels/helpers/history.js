// The first stage change of a task is recorded when it is created, so it has
// no "from" stage. A later change without "from" stage means that stage was
// deleted afterwards.
const CREATED_TOLERANCE_MS = 5000;

export const HISTORY_TYPES = {
  CREATED: 'created',
  ENTERED: 'entered',
  MOVED: 'moved',
};

const timeOf = isoDate => new Date(isoDate).getTime();

// Stage history of a task, newest first, ready to be shown.
export const historyRows = task => {
  const changes = task?.stage_changes || [];
  const createdAt = timeOf(task?.created_at);

  return changes
    .filter(change => change.to_stage)
    .map(change => {
      let type = HISTORY_TYPES.MOVED;
      if (!change.from_stage) {
        const isCreation =
          Math.abs(timeOf(change.changed_at) - createdAt) <=
          CREATED_TOLERANCE_MS;
        type = isCreation ? HISTORY_TYPES.CREATED : HISTORY_TYPES.ENTERED;
      }
      return {
        id: change.id,
        type,
        from: change.from_stage,
        to: change.to_stage,
        userName: change.user?.name || '',
        changedAt: change.changed_at,
      };
    })
    .reverse();
};
