import * as Ajv2020Module from "npm:ajv@8.17.1/dist/2020.js";
import * as addFormatsModule from "npm:ajv-formats@3.0.1";

type AjvConstructor = new (options: { allErrors: boolean; strict: boolean; validateFormats: boolean }) => {
  compile(schema: unknown): ((value: unknown) => boolean) & { errors?: unknown[] };
};
const Ajv2020 = (Ajv2020Module as unknown as { default: AjvConstructor }).default;
const addFormats = (addFormatsModule as unknown as { default: (ajv: unknown) => void }).default;

Deno.test("AJV 2020 and formats load in the Supabase Deno runtime", () => {
  const ajv = new Ajv2020({ allErrors: true, strict: true, validateFormats: true });
  addFormats(ajv);
  const validate = ajv.compile({
    $schema: "https://json-schema.org/draft/2020-12/schema",
    type: "object",
    properties: { startsAt: { type: "string", format: "date-time" } },
    required: ["startsAt"],
    additionalProperties: false,
  });
  if (!validate({ startsAt: "2027-06-12T09:00:00Z" })) throw new Error("Valid date-time was rejected.");
  if (validate({ startsAt: "not-a-date" })) throw new Error("Invalid date-time was accepted.");
});
