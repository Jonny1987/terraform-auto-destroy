# The permissions which the lambda function needs to destroy the resources in example/main

data "aws_iam_policy_document" "destroy_stack_policy_document" {
  statement {
    sid = "ReadStack"

    # EC2 does not support resource-level permissions for its Describe actions
    actions = [
      "ec2:Describe*"
    ]

    resources = [
      "*",
    ]
  }

  statement {
    sid = "DestroyStack"

    # The IDs of the resources are not known until the stack has been created, so these actions
    # are restricted to the region which the stack is created in
    actions = [
      "ec2:TerminateInstances",
      "ec2:DeleteSecurityGroup",
      "ec2:DisassociateRouteTable",
      "ec2:DeleteRouteTable",
      "ec2:DetachInternetGateway",
      "ec2:DeleteInternetGateway",
      "ec2:ReplaceNetworkAclAssociation",
      "ec2:DeleteNetworkAcl",
      "ec2:DeleteSubnet",
      "ec2:DeleteVpc"
    ]

    resources = [
      "*",
    ]

    condition {
      test     = "StringEquals"
      variable = "aws:RequestedRegion"
      values   = [var.region]
    }
  }
}

resource "aws_iam_policy" "destroy_stack_policy" {
  name   = "automatic_terraform_destroy_lambda_stack_policy"
  policy = data.aws_iam_policy_document.destroy_stack_policy_document.json
}

resource "aws_iam_role_policy_attachment" "destroy_stack_attachment" {
  role       = aws_iam_role.lambda_role.name
  policy_arn = aws_iam_policy.destroy_stack_policy.arn
}
