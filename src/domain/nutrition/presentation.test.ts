import {describe,it,expect} from "vitest";
import {localDate,amount} from "./presentation";
describe("presentation",()=>{it("handles IST midnight",()=>expect(localDate("Asia/Kolkata",new Date("2026-12-11T19:00:00Z"))).toBe("2026-12-12"));it("preserves unknown vs zero",()=>{expect(amount(null)).toBe("—");expect(amount(0)).toBe("0");});});
