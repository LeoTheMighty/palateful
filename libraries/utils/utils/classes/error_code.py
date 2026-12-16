from enum import unique

from utils.classes.enum import BaseEnum


@unique
class ErrorCode(BaseEnum):
    """
    Enum for all possible error codes.
    """
    # "Internal error" - Default error code.
    INTERNAL_ERROR = 1

    # "Document too large" - Document exceeds the allowed byte size.
    DOCUMENT_TOO_LARGE = 2

    # "Document too long" - Document exceeds the allowed character count.
    DOCUMENT_TOO_LONG = 3

    # "OpenAI APIConnectionError" - Issue connecting to OpenAI services.
    OPENAI_API_CONNECTION_ERROR = 4

    # "OpenAI APITimeoutError" - Request timed out. Retryable.
    OPENAI_API_TIMEOUT_ERROR = 5

    # "OpenAI AuthenticationError" - Invalid, expired, or revoked API key or token.
    OPENAI_AUTHENTICATION_ERROR = 6

    # "OpenAI BadRequestError" - Malformed request or missing required parameters.
    OPENAI_BAD_REQUEST_ERROR = 7

    # "OpenAI ConflictError" - Resource was updated by another request.
    OPENAI_CONFLICT_ERROR = 8

    # "OpenAI InternalServerError" - Issue on OpenAI's side. Retryable.
    OPENAI_INTERNAL_SERVER_ERROR = 9

    # "OpenAI NotFoundError" - Requested resource does not exist.
    OPENAI_NOT_FOUND_ERROR = 10

    # "OpenAI PermissionDeniedError" - Lack of access to the requested resource.
    OPENAI_PERMISSION_DENIED_ERROR = 11

    # "OpenAI RateLimitError" - Rate limit exceeded. Retryable.
    OPENAI_RATE_LIMIT_ERROR = 12

    # "OpenAI UnprocessableEntityError" - Unable to process request despite proper format.
    # Retryable.
    OPENAI_UNPROCESSABLE_ENTITY_ERROR = 13

    # "OpenAI Error" - General OpenAI error.
    OPENAI_GENERAL_ERROR = 14

    # "S3 error" - Error response from Amazon S3 service.
    S3_ERROR = 15

    # "Invalid summary data type" - The provided data type is not valid for summarization.
    INVALID_SUMMARY_DATA_TYPE = 16

    # "Invalid summary strategy" - The provided summarization strategy is not valid.
    INVALID_SUMMARY_STRATEGY = 17

    # "SQS failure" - Error response from the Amazon SQS service.
    SQS_FAILURE = 18

    # "Invalid endpoint result" - The result of the endpoint is not valid.
    INVALID_ENDPOINT_RESULT = 19

    # "Invalid document content" - The provided summary content is not valid.
    INVALID_DOCUMENT_CONTENT = 20

    # "Token limit exceeded" - The token limit for the context window has been exceeded.
    TOKEN_LIMIT_EXCEEDED = 21

    # "DB Rollback Error" - The transaction failed causing a DB rollback.
    DB_ROLLBACK_ERROR = 22

    # "Invalid Language Code" - The provided language code is not valid.
    INVALID_LANGUAGE_CODE = 23

    # "Database Lock Error" - Error acquiring a lock on the database.
    DATABASE_LOCK_ERROR = 24

    # "Failed to start step function" - Error starting the step function.
    FAILED_TO_START_STEP_FUNCTION = 25

    # Failed to parse the document
    DOCUMENT_PARSE_ERROR = 26

    # Document Is Scanned Error
    DOCUMENT_IS_SCANNED = 27

    # Thread not found Error
    THREAD_NOT_FOUND = 28

    # Chat not found Error
    CHAT_NOT_FOUND = 29

    # Summary not found Error
    SUMMARY_NOT_FOUND = 30

    # Document not found Error
    DOCUMENT_NOT_FOUND = 31

    # API Error
    API_ERROR = 32

    # Webhook Error
    WEBHOOK_ERROR = 33

    # Unexpected API output - output from an API, tool, or agent is malformed or not as expected.
    UNEXPECTED_API_OUTPUT = 34

    # Service not supported
    SERVICE_NOT_SUPPORTED = 35

    # Unsupported item type
    UNSUPPORTED_ITEM_TYPE = 36

    # Invalid request - The request parameters are invalid or malformed
    INVALID_REQUEST = 37

    # Auth errors (40-49)
    INVALID_TOKEN = 40
    TOKEN_EXPIRED = 41
    USER_NOT_FOUND = 42
    UNAUTHORIZED = 43
    FORBIDDEN = 44
    # Account deletion (workstream account-deletion, plan 78df0d).
    # "Account deleted" - The token belongs to an identity deleted after it
    # was issued; it can never authenticate again. Not retryable.
    ACCOUNT_DELETED = 45
    # "Account deletion unavailable" - The Auth0 Management credentials are
    # not configured, so self-service deletion is off. Nothing was changed.
    ACCOUNT_DELETION_UNAVAILABLE = 46
    # "Account deletion failed" - The identity could not be deleted; the
    # transaction was rolled back and nothing was changed. Retryable.
    ACCOUNT_DELETION_FAILED = 47
    # "Admin account deletion refused" - Admin accounts cannot be deleted
    # in-app (same rule as services/api/scripts/delete_user.py).
    ADMIN_ACCOUNT_DELETION_REFUSED = 48
    # "Confirmation required" - The request did not carry the exact
    # confirmation string.
    ACCOUNT_DELETION_CONFIRMATION_REQUIRED = 49

    # Recipe Book errors (100-109)
    RECIPE_BOOK_NOT_FOUND = 100
    RECIPE_BOOK_ACCESS_DENIED = 101
    DUPLICATE_RECIPE_BOOK_NAME = 102

    # Recipe errors (110-119)
    RECIPE_NOT_FOUND = 110
    RECIPE_ACCESS_DENIED = 111
    DUPLICATE_RECIPE_NAME = 112
    RECIPE_NOT_ARCHIVED = 113

    # Ingredient errors (120-129)
    INGREDIENT_NOT_FOUND = 120
    DUPLICATE_INGREDIENT = 121
    INVALID_INGREDIENT_QUANTITY = 122
    INGREDIENT_INPUT_REQUIRED = 123

    # Meal Event errors (130-139)
    MEAL_EVENT_NOT_FOUND = 130
    MEAL_EVENT_ACCESS_DENIED = 131
    MEAL_EVENT_INVALID_STATUS = 132
    MEAL_EVENT_PARTICIPANT_NOT_FOUND = 133
    MEAL_EVENT_ALREADY_PARTICIPANT = 134
    MEAL_EVENT_RECIPE_XOR_MEAL = 135

    # Shopping List errors (140-149)
    SHOPPING_LIST_NOT_FOUND = 140
    SHOPPING_LIST_ACCESS_DENIED = 141
    SHOPPING_LIST_ITEM_NOT_FOUND = 142

    # Timer errors (150-159)
    TIMER_NOT_FOUND = 150
    TIMER_INVALID_STATUS = 151
    TIMER_ALREADY_COMPLETED = 152

    # Import errors (160-179)
    IMPORT_JOB_NOT_FOUND = 160
    IMPORT_JOB_ACCESS_DENIED = 161
    IMPORT_JOB_INVALID_STATUS = 162
    IMPORT_JOB_CANCELLED = 163
    IMPORT_ITEM_NOT_FOUND = 164
    IMPORT_ITEM_INVALID_STATUS = 165
    IMPORT_EXTRACTION_FAILED = 166
    IMPORT_URL_FETCH_FAILED = 167
    IMPORT_INVALID_SOURCE_TYPE = 168
    IMPORT_NO_RECIPE_DATA = 169
    IMPORT_INGREDIENT_MATCH_FAILED = 170

    # Shopping List Sharing errors (180-199)
    SHOPPING_LIST_NOT_SHARED = 180
    SHOPPING_LIST_ALREADY_MEMBER = 181
    SHOPPING_LIST_INVALID_SHARE_CODE = 182
    SHOPPING_LIST_CANNOT_REMOVE_OWNER = 183
    SHOPPING_LIST_MEMBER_NOT_FOUND = 184
    SHOPPING_LIST_SHARE_LIMIT_REACHED = 185
    SHOPPING_LIST_CANNOT_LEAVE_AS_OWNER = 186

    # General errors (200-219)
    NOT_FOUND = 200
    VALIDATION_ERROR = 201
    CONFLICT = 202
    RATE_LIMITED = 203

    # Friends/Social errors (220-239)
    FRIEND_REQUEST_NOT_FOUND = 220
    FRIENDSHIP_NOT_FOUND = 221
    ALREADY_FRIENDS = 222
    FRIEND_REQUEST_ALREADY_SENT = 223
    FRIEND_REQUEST_ALREADY_RECEIVED = 224
    CANNOT_FRIEND_SELF = 225
    USERNAME_TAKEN = 226
    USERNAME_INVALID = 227
    USERNAME_RESERVED = 228
    USERNAME_CHANGE_COOLDOWN = 229
    # Block / report (ugcrb1). USER_BLOCKED is returned in both directions:
    # to the blocker and to the user they blocked.
    USER_BLOCKED = 230
    CANNOT_BLOCK_SELF = 231
    CANNOT_REPORT_SELF = 232
    BLOCK_NOT_FOUND = 233

    # Invitation errors (240-249)
    INVITATION_NOT_FOUND = 240
    INVITATION_ACCESS_DENIED = 241
    INVITATION_ALREADY_SENT = 242
    INVITATION_EXPIRED = 243
    INVITATION_NOT_PENDING = 244
    INVITATION_INVALID_RESOURCE_TYPE = 245
    INVITATION_INVALID_ROLE = 246
    INVITATION_SELF_INVITE = 247
    INVITATION_ALREADY_MEMBER = 248

    # Invite Link errors (250-259)
    INVITE_LINK_NOT_FOUND = 250
    INVITE_LINK_INACTIVE = 251
    INVITE_LINK_EXPIRED = 252
    INVITE_LINK_MAX_USES_REACHED = 253
    INVITE_LINK_ACCESS_DENIED = 254

    # AI Chat errors (260)
    TOKEN_CAP_EXCEEDED = 260

    # Calendar errors (261-269)
    CALENDAR_CANNOT_DELETE_LAST = 261
    CALENDAR_NOT_FOUND = 262
    CALENDAR_ACCESS_DENIED = 263
    MEAL_EVENT_CALENDAR_REQUIRED = 264
    RECURRENCE_RULE_CALENDAR_REQUIRED = 265
    CALENDAR_OWNER_TRANSFER_REQUIRED = 266
    CALENDAR_INVALID_ROLE = 267
    CALENDAR_OWNER_TRANSFER_CONFLICT = 268
    CALENDAR_OWNER_CANNOT_LEAVE = 269

    # Pantry errors (270-289)
    PANTRY_NOT_FOUND = 270
    PANTRY_ACCESS_DENIED = 271
    PANTRY_INGREDIENT_NOT_FOUND = 272
    PANTRY_INVALID_STORAGE_LOCATION = 273

    # Share / file-upload errors (290-299)
    FILE_TOO_LARGE = 290
    UNSUPPORTED_MIME = 291
    OBJECT_NOT_READY = 292
    CROSS_USER_KEY = 293
    DUPLICATE_IMPORT = 294

    # Meal errors (300-319)
    MEAL_NOT_FOUND = 300
    MEAL_ACCESS_DENIED = 301
    MEAL_COMPONENT_UNREADABLE = 302
    MEAL_COMPONENT_DUPLICATE = 303
    MEAL_MIN_COMPONENTS = 304
    MEAL_REORDER_MISMATCH = 305
    MEAL_COMPONENT_UNAVAILABLE = 306
    MEAL_ALREADY_ARCHIVED = 307
    MEAL_NOT_ARCHIVED = 308
    MEAL_COMPONENT_NOT_FOUND = 309

    # AI consent errors (320-329) — aicns1, Apple 5.1.2(i).
    # The user has not granted consent to send their content to a
    # third-party AI provider (unanswered, declined, withdrawn, or granted
    # for an older disclosure). The app renders this as "turn on AI
    # features in Settings", never as a generic failure.
    AI_CONSENT_REQUIRED = 320
    # PUT /v1/users/me/ai-consent granted a disclosure version other than
    # the current one: the app is showing outdated disclosure text.
    AI_CONSENT_VERSION_MISMATCH = 321
    # PUT /v1/users/me/privacy-policy-notice named a policy version other
    # than the current one: the app's "what changed" copy is for a different
    # page than the one that is live (pvnote1).
    PRIVACY_POLICY_VERSION_MISMATCH = 322
