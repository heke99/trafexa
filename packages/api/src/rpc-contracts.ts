export interface CriticalRpcContracts {
  start_dispatch_command: {
    Args: {
      p_organization_id: string;
      p_transport_order_id: string;
      p_policy_version_id: string | null;
      p_expected_version: number;
      p_idempotency_key: string;
      p_payload_hash: string;
      p_actor_user_id: string | null;
      p_api_credential_id: string | null;
      p_request_id: string;
      p_correlation_id: string;
    };
    Returns: {
      started: boolean;
      reason?: string;
      dispatch_run_id?: string;
      offer_id?: string;
      recipient_count?: number;
      current_version?: number;
    };
  };
  accept_offer_command: {
    Args: {
      p_organization_id: string;
      p_offer_id: string;
      p_expected_version: number;
      p_device_request_id: string;
      p_actor_user_id: string;
      p_request_id: string;
      p_correlation_id: string;
    };
    Returns: {
      accepted: boolean;
      reason?: string | null;
      assignment_id?: string;
      transport_order_id?: string;
      status?: string;
      status_version?: number;
      current_version?: number;
    };
  };
  submit_assignment_event_command: {
    Args: {
      p_organization_id: string;
      p_assignment_id: string;
      p_event_type: string;
      p_client_event_id: string;
      p_device_id: string;
      p_sequence_number: number;
      p_stop_id: string | null;
      p_occurred_at_device: string;
      p_expected_assignment_version: number;
      p_payload_schema_version: number;
      p_payload: Record<string, unknown>;
      p_actor_user_id: string;
      p_request_id: string;
      p_correlation_id: string;
    };
    Returns: {
      accepted: boolean;
      duplicate?: boolean;
      reason?: string;
      tracking_event_id?: string;
      transport_status?: string;
      transport_version?: number;
      assignment_version?: number;
      stop_id?: string | null;
      stop_status?: string | null;
      allowed_actions?: string[];
      current_transport_status?: string;
      current_transport_version?: number;
      current_assignment_version?: number;
    };
  };
  validate_transport_order_command: {
    Args: {
      p_organization_id: string;
      p_transport_order_id: string;
      p_actor_user_id: string | null;
      p_api_credential_id: string | null;
    };
    Returns: {
      valid: boolean;
      errors: Array<{ code: string }>;
      transport_order_id: string;
      current_status: string;
      current_version: number;
    };
  };
  confirm_transport_order_command: {
    Args: TransportTransitionArgs;
    Returns: TransportTransitionResult;
  };
  ready_transport_order_command: {
    Args: TransportTransitionArgs;
    Returns: TransportTransitionResult;
  };
  complete_transport_order_command: {
    Args: TransportTransitionArgs;
    Returns: TransportTransitionResult;
  };
  complete_assignment_command: {
    Args: {
      p_organization_id: string;
      p_assignment_id: string;
      p_expected_assignment_version: number;
      p_actor_user_id: string | null;
      p_api_credential_id: string | null;
      p_request_id: string;
      p_correlation_id: string;
    };
    Returns: {
      completed: boolean;
      duplicate?: boolean;
      reason?: string;
      assignment_id?: string;
      assignment_version?: number;
      transport_order_id?: string;
      transport_status?: string;
      transport_version?: number;
      financials?: unknown;
      current_version?: number;
    };
  };
}

export interface TransportTransitionArgs {
  p_organization_id: string;
  p_transport_order_id: string;
  p_expected_version: number;
  p_idempotency_key: string;
  p_actor_user_id: string | null;
  p_api_credential_id: string | null;
  p_request_id: string;
  p_correlation_id: string;
}

export interface TransportTransitionResult {
  changed: boolean;
  reason?: string;
  status?: string;
  version?: number;
  current_status?: string;
  current_version?: number;
  validation?: unknown;
}

export type CriticalRpcName = keyof CriticalRpcContracts;
export type CriticalRpcArgs<Name extends CriticalRpcName> =
  CriticalRpcContracts[Name]["Args"];
export type CriticalRpcReturn<Name extends CriticalRpcName> =
  CriticalRpcContracts[Name]["Returns"];
