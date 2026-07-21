import { z } from "zod";
import { authenticateUserIdentity } from "@web/lib/api-auth";
import { apiRpc } from "@web/lib/api-rpc";
import { errorResponse } from "@web/lib/http";
import { getRequestContext } from "@web/lib/request-context";
import { rpcError, rpcJson } from "@web/lib/route-execution";
import { authErrorResponse, parseJson } from "@web/lib/route-helpers";
const schema = z.object({
  legalName: z.string().min(2).max(200),
  tradingName: z.string().max(200).optional(),
  registrationNumber: z.string().max(80).optional(),
  countryCode: z.string().length(2).default("SE"),
  locale: z.string().default("sv-SE"),
  timezone: z.string().default("Europe/Stockholm"),
  currencyCode: z.string().length(3).default("SEK"),
});
export async function POST(request: Request) {
  const context = getRequestContext(request);
  try {
    const identity = await authenticateUserIdentity(context);
    const body = await parseJson(request, schema, context);
    if (body instanceof Response) return body;
    const { data, error } = await apiRpc(
      identity.client,
      "bootstrap_organization",
      {
        p_actor_user_id: identity.userId,
        p_legal_name: body.legalName,
        p_trading_name: body.tradingName ?? "",
        p_registration_number: body.registrationNumber ?? "",
        p_country_code: body.countryCode,
        p_locale: body.locale,
        p_timezone: body.timezone,
        p_currency_code: body.currencyCode,
      },
    );
    return error
      ? rpcError(error, context, "onboarding_failed")
      : rpcJson(data, context, 201);
  } catch (error) {
    return (
      authErrorResponse(error, context) ??
      errorResponse(
        "internal_error",
        "The request could not be completed.",
        context.requestId,
        500,
      )
    );
  }
}
