data "aws_caller_identity" "current" {}

locals {
  account_id = data.aws_caller_identity.current.account_id

  # Built from the function name, so the policy can refer to the function without a dependency cycle
  lambda_function_arn = "arn:aws:lambda:${var.region}:${local.account_id}:function:${var.lambda_function_name}"
  lambda_log_group    = "arn:aws:logs:${var.region}:${local.account_id}:log-group:/aws/lambda/${var.lambda_function_name}"

  # The names which the auto_destroy module gives to the resources it creates in the main directory
  alarm_arn     = "arn:aws:cloudwatch:${var.region}:${local.account_id}:alarm:unused_lb"
  sns_topic_arn = "arn:aws:sns:${var.region}:${local.account_id}:run_terraform_destroy_lambda"
}

resource "aws_iam_role" "lambda_role" {
  name               = "automatic_terraform_destroy_lambda"
  assume_role_policy = data.aws_iam_policy_document.lambda_trust_policy.json
}

data "aws_iam_policy_document" "lambda_trust_policy" {
  statement {
    actions = ["sts:AssumeRole"]

    principals {
      type        = "Service"
      identifiers = ["lambda.amazonaws.com"]
    }
  }
}

data "aws_iam_policy_document" "lambda_execution_policy_document" {
  statement {
    sid = "WriteOwnLogs"

    actions = [
      "logs:CreateLogGroup",
      "logs:CreateLogStream",
      "logs:PutLogEvents"
    ]

    resources = [
      local.lambda_log_group,
      "${local.lambda_log_group}:*",
    ]
  }

  statement {
    sid = "ListStateBucket"

    actions = [
      "s3:ListBucket"
    ]

    resources = [
      "arn:aws:s3:::${var.state_bucket}",
    ]
  }

  statement {
    sid = "ReadWriteState"

    actions = [
      "s3:PutObject",
      "s3:GetObject"
    ]

    resources = [
      "arn:aws:s3:::${var.state_bucket}/*",
    ]
  }

  dynamic "statement" {
    for_each = var.state_lock_table == null ? [] : [var.state_lock_table]

    content {
      sid = "LockState"

      actions = [
        "dynamodb:DescribeTable",
        "dynamodb:GetItem",
        "dynamodb:PutItem",
        "dynamodb:DeleteItem"
      ]

      resources = [
        "arn:aws:dynamodb:${var.region}:${local.account_id}:table/${statement.value}",
      ]
    }
  }

  # The statements below cover the resources which the auto_destroy module creates in the main
  # directory, since they are destroyed along with it

  statement {
    sid = "ReadAlarms"

    actions = [
      "cloudwatch:DescribeAlarms"
    ]

    resources = [
      "arn:aws:cloudwatch:${var.region}:${local.account_id}:alarm:*",
    ]
  }

  statement {
    sid = "DestroyAlarm"

    actions = [
      "cloudwatch:ListTagsForResource",
      "cloudwatch:DeleteAlarms"
    ]

    resources = [
      local.alarm_arn,
    ]
  }

  statement {
    sid = "DestroyTopic"

    actions = [
      "sns:GetTopicAttributes",
      "sns:ListTagsForResource",
      "sns:DeleteTopic"
    ]

    resources = [
      local.sns_topic_arn,
    ]
  }

  statement {
    sid = "DestroySubscription"

    # SNS does not support resource-level permissions for these two actions
    actions = [
      "sns:GetSubscriptionAttributes",
      "sns:Unsubscribe"
    ]

    resources = [
      "*",
    ]
  }

  statement {
    sid = "RemoveOwnTrigger"

    actions = [
      "lambda:GetFunction",
      "lambda:GetFunctionCodeSigningConfig",
      "lambda:GetPolicy",
      "lambda:RemovePermission"
    ]

    resources = [
      local.lambda_function_arn,
    ]
  }
}

resource "aws_iam_policy" "lambda_execution_policy" {
  name   = "automatic_terraform_destroy_lambda_policy"
  policy = data.aws_iam_policy_document.lambda_execution_policy_document.json
}

resource "aws_iam_role_policy_attachment" "lambda_execution_attachment" {
  role       = aws_iam_role.lambda_role.name
  policy_arn = aws_iam_policy.lambda_execution_policy.arn
}

# The permissions needed to destroy everything else in the main directory
resource "aws_iam_role_policy_attachment" "stack_policy_attachment" {
  count = length(var.stack_policy_arns)

  role       = aws_iam_role.lambda_role.name
  policy_arn = var.stack_policy_arns[count.index]
}
