const totalMessageHeight = (total, element) => {
  return total + element.scrollHeight;
};

export const calculateScrollTop = (
  conversationPanelHeight,
  parentHeight,
  relevantMessages
) => {
  // add up scrollHeight of a `relevantMessages`
  let combinedMessageScrollHeight = [...relevantMessages].reduce(
    totalMessageHeight,
    0
  );
  return (
    conversationPanelHeight - combinedMessageScrollHeight - parentHeight / 2
  );
};

// The position above can stop short of the end of a tall message (a location,
// a contact, an image). A message that fits in the panel is shown in full.
export const calculateLastMessageScrollTop = (
  { scrollHeight, clientHeight },
  parentHeight,
  lastMessage
) => {
  const scrollTop = calculateScrollTop(
    scrollHeight,
    parentHeight,
    lastMessage ? [lastMessage] : []
  );
  const fits = !lastMessage || lastMessage.scrollHeight <= clientHeight;
  return fits ? Math.max(scrollTop, scrollHeight - clientHeight) : scrollTop;
};
