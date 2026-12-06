# terraform-auto-destroy

Terraform code that tears down an AWS stack automatically once it has been idle for a set number of minutes, so temporary infrastructure stops costing money when nobody is using it.

A CloudWatch alarm watches the network traffic of one EC2 instance. When the instance has received no traffic for the configured time, the alarm publishes to an SNS topic, which invokes a Lambda function that runs `terraform destroy` on the stack.

**Status:** working prototype (2023). The pattern is generic, but parts of the code still carry values from the project it was written for. See [Limitations](#limitations) before using it.

## How it works

```mermaid
flowchart LR
    EC2[EC2 instance<br/>NetworkIn metric] --> Alarm[CloudWatch alarm<br/>no traffic for N minutes]
    Alarm --> SNS[SNS topic]
    SNS --> Lambda[Lambda<br/>Python 3.9 + Terraform layer]
    Lambda -->|terraform destroy| Stack[Your stack in main/]
```

The repository has two parts:

| Path | What it is |
| --- | --- |
| `auto_destroy/` | A Terraform module you call from your own stack. It creates the CloudWatch alarm (`NetworkIn` sum of 0 over 60-second periods), the SNS topic, the Lambda subscription and the permission that lets SNS invoke the function. |
| `lambda/` | A Terraform project (not a module) that creates the destroy function. At apply time it zips your stack's directory together with `terraform_destroy_lambda.py` into the Lambda payload. The function copies that payload to `/tmp`, then runs `terraform init` and `terraform destroy -auto-approve` using a Terraform binary supplied by a Lambda layer. |
| `example/` | The stack this was built for: a pool of EC2 instances behind an nginx stream load balancer in a VPC restricted to the caller's IP, with S3 remote state. |

Points of interest:

- Terraform runs inside Lambda, from a custom layer, against the same remote state as your workstation.
- `lambda/` is copied next to your stack rather than consumed as a module, because it has to read a sibling directory and Terraform modules cannot see parent or sibling paths.
- The alarm, topic and subscription live in your stack, so they are destroyed along with it. The Lambda function is a separate project and survives for the next run.
- The example passes the function name between the two projects with a `terraform_remote_state` data source instead of hard-coding it.
- The function's IAM role is limited to the state bucket, its own log group and the alarm, topic and trigger that the module creates. Permission to destroy the rest of the stack is passed in as separate policies (see [Permissions](#permissions)).

## Tech stack

Terraform (>= 1.1.7, AWS provider ~> 4.5), AWS CloudWatch, SNS, Lambda (Python 3.9) with Lambda layers, IAM, EC2 and VPC, S3 remote state.

## Getting started

### Prerequisites

- Terraform >= 1.4 (the payload step uses `terraform_data`), plus the AWS CLI credentials Terraform normally uses.
- `zip` on the machine that runs `terraform apply`.
- A remote state backend (for example S3) for your stack. The Lambda function runs `terraform init` on a fresh copy of the code, so local state will not work.
- A Lambda layer named `terraform-git-layer` in the target region, with the Terraform `linux_amd64` binary at the root of the layer (it is called as `/opt/terraform`) and git with its libraries under `/opt/lib`. [lambda-yum-layer-maker](https://github.com/Jonny1987/lambda-yum-layer-maker) builds layers from yum packages.

### Layout

Your stack and the Lambda project must be sibling directories:

```
parent/
├── main/      your Terraform stack, containing the EC2 instance to monitor
└── lambda/    copied from this repository
```

### 1. Copy `lambda/` next to your stack

From the parent directory of `main/`:

```bash
git clone https://github.com/Jonny1987/terraform-auto-destroy.git /tmp/terraform-auto-destroy
cp -r /tmp/terraform-auto-destroy/lambda .
```

Then check the [Limitations](#limitations): the destroy arguments in `terraform_destroy_lambda.py` are still specific to the example stack.

### 2. Call the module from your stack

In `main/`:

```hcl
module "auto_destroy" {
  source = "git::https://github.com/Jonny1987/terraform-auto-destroy.git//auto_destroy"

  instance_id              = aws_instance.example.id
  lb_max_idle_time_minutes = 5
  lambda_function_name     = "terraform_destroy"
}
```

### 3. Create the Lambda function, then the stack

```bash
cd lambda
terraform init
terraform apply \
  -var main_directory_name=main \
  -var region=<region> \
  -var state_bucket=<state bucket> \
  -var 'stack_policy_arns=["<policy arn>"]'

cd ../main
terraform init
terraform apply
```

The Lambda function must exist first, because the module looks it up by name. Once the monitored instance has had no inbound traffic for the configured number of minutes, the stack is destroyed.

## Configuration

`auto_destroy` module:

| Variable | Required | Description |
| --- | --- | --- |
| `instance_id` | yes | ID of the EC2 instance whose `NetworkIn` metric is monitored. |
| `lb_max_idle_time_minutes` | yes | Consecutive idle minutes before the destroy function is called. |
| `lambda_function_name` | no (default `terraform_destroy`) | Name of the function created by `lambda/`. |

`lambda/` project:

| Variable | Required | Description |
| --- | --- | --- |
| `main_directory_name` | yes | Name of the sibling directory that is zipped into the payload. |
| `lambda_function_name` | no (default `terraform_destroy`) | Name of the function in AWS. Also exposed as an output. |
| `region` | yes | Region the function is created in. It must be the region of the stack. |
| `state_bucket` | yes | S3 bucket that holds the stack's Terraform state. |
| `state_lock_table` | no | DynamoDB table used for state locking, if the backend has one. |
| `stack_policy_arns` | no (default `[]`) | ARNs of IAM policies that let the function destroy your stack. See [Permissions](#permissions). |

The function runs with a 300-second timeout and 1024 MB of memory, and sets `LD_LIBRARY_PATH=/opt/lib` so that git from the layer can find its shared libraries.

## Permissions

The role created in `lambda/iam_lambda.tf` allows only what every stack needs:

- reading and writing objects in `state_bucket`, and locking through `state_lock_table` when it is set;
- writing to the function's own CloudWatch log group;
- reading and deleting the alarm, SNS topic and subscription created by `auto_destroy`, and removing the SNS trigger from the function itself.

It cannot touch anything else in your stack. Write IAM policies for the resources your stack creates (the read calls Terraform makes when it refreshes, plus the delete calls) and pass their ARNs in `stack_policy_arns`. `example/lambda/iam_stack.tf` is the policy for the example stack: EC2 `Describe*`, plus the specific delete and terminate actions restricted to the stack's region.

## Limitations

This was extracted from one project and has not been fully generalised. Before using it elsewhere, change the following:

- **Destroy arguments:** `lambda/terraform_destroy_lambda.py` passes `-var n_proxies=200`, a variable from the example stack, and always works in `/tmp/main`, so the stack directory has to be called `main` whatever `main_directory_name` says.
- **IAM actions:** the policies list the API calls that version 4.5 of the AWS provider makes during a destroy. Another provider version, or other resource types, may need more. If a destroy fails with an access error, the missing action is in the function's CloudWatch logs.
- **Fixed names:** the alarm (`unused_lb`), SNS topic and IAM role names are fixed, so only one stack per account and region can use the module as it stands.
- **Destroy time:** the destroy must finish within the 300-second Lambda timeout.
- **Naming:** `lb_max_idle_time_minutes` refers to a load balancer because the original stack monitored an EC2 instance acting as one. The metric is always EC2 `NetworkIn`.
- **Example:** `example/` is a snapshot of the original stack. Its backend blocks have placeholders for the state bucket and region, and it takes the AMI IDs and key pair name as variables. It also differs from `lambda/`: it builds the Terraform layer from a local `terraform.zip` and uses a public git layer from [lambci/git-lambda-layer](https://github.com/lambci/git-lambda-layer), which is now archived. Treat it as a reference, not something to apply unchanged.
- There are no automated tests.

## FAQ

**Why is `lambda/` copied instead of used as a module?**
It needs to zip the sibling `main/` directory, and modules cannot reference parent or sibling directories.

**How do I avoid hard-coding the function name in `main/`?**
Give `lambda/` a remote backend and read its `lambda_function_name` output in `main/` with a `terraform_remote_state` data source, as `example/main/ec2.tf` does.

**Why is `LD_LIBRARY_PATH` set on the function?**
Lambda mounts layers under `/opt`. The git layer keeps its shared libraries in `/opt/lib`, and git needs them so that Terraform can fetch modules from git sources.

## Author

Built by [Jonny1987](https://github.com/Jonny1987).
