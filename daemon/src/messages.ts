import type { Language } from "./config";

/** Lines the daemon itself says (not the agents). English by default, Korean when the setting is on. */
export const say = {
  ack: (lang: Language, task: string) =>
    lang === "ko" ? `알겠어요. Mac mini에서 "${task}" 시작할게요.` : `Got it. Starting "${task}" on the Mac mini.`,
  launchFailed: (lang: Language, task: string) =>
    lang === "ko"
      ? `"${task}"를 시작하지 못했어요. Mac mini에서 확인이 필요해요.`
      : `I couldn't start "${task}". It needs a look on the Mac mini.`,
  noProject: (lang: Language) =>
    lang === "ko"
      ? "어느 프로젝트에서 할지 모르겠어요. 앱에서 기본 프로젝트를 정해 주세요."
      : "I don't know which project to use. Set a default project in the app.",
  replyLost: (lang: Language, task: string) =>
    lang === "ko"
      ? `"${task}"에 보낸 답이 전달되지 않았어요. 그 작업이 지금 답을 기다리지 않고 있어요.`
      : `Your reply to "${task}" didn't get through. That task isn't waiting for an answer right now.`,
  permission: (lang: Language, what: string) =>
    lang === "ko"
      ? `허락이 필요해요: ${what}. Mac mini에서 확인해 주세요.`
      : `It needs your permission: ${what}. Please check on the Mac mini.`,
  failed: (lang: Language) =>
    lang === "ko" ? "작업이 멈췄어요. 오류가 났어요." : "It stopped. Something went wrong.",
  untitled: (lang: Language, project: string | null) =>
    lang === "ko" ? `${project ?? "작업"} 세션` : `${project ?? "A"} session`,
};
