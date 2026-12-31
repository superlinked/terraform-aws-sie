# SIE EKS Terraform - VPC availability zone tests
#
# Run with: terraform test -filter=tests/availability_zones.tftest.hcl
# Uses mock providers, so no cloud credentials are needed.

mock_provider "aws" {
  mock_data "aws_availability_zones" {
    defaults = {
      names = ["eu-central-1a", "eu-central-1b", "eu-central-1c"]
    }
  }

  mock_data "aws_ec2_instance_type_offerings" {
    defaults = {
      locations = ["eu-central-1a", "eu-central-1b", "eu-central-1c"]
    }
  }

  mock_data "aws_caller_identity" {
    defaults = {
      account_id = "123456789012"
      arn        = "arn:aws:iam::123456789012:user/test"
    }
  }

  mock_data "aws_iam_session_context" {
    defaults = {
      arn        = "arn:aws:iam::123456789012:user/test"
      issuer_arn = "arn:aws:iam::123456789012:user/test"
    }
  }

  mock_data "aws_partition" {
    defaults = {
      partition  = "aws"
      dns_suffix = "amazonaws.com"
    }
  }

  mock_data "aws_region" {
    defaults = {
      name   = "eu-central-1"
      region = "eu-central-1"
    }
  }

  mock_data "aws_iam_policy_document" {
    defaults = {
      json = "{\"Version\":\"2012-10-17\",\"Statement\":[]}"
    }
  }
}

mock_provider "helm" {}
mock_provider "kubernetes" {}
mock_provider "random" {}

variables {
  project_name            = "sie-test"
  enable_private_endpoint = true
}

# =============================================================================
# GPU types offered in several zones
# =============================================================================

run "spans_the_zones_that_offer_the_gpu_type" {
  command = plan

  assert {
    condition     = local.vpc_azs == tolist(["eu-central-1a", "eu-central-1b", "eu-central-1c"])
    error_message = "The VPC should span the three zones that offer the GPU type"
  }
}

run "adds_no_zone_when_two_offer_the_gpu_type" {
  command = plan

  override_data {
    target = data.aws_ec2_instance_type_offerings.gpu
    values = {
      locations = ["eu-central-1b", "eu-central-1c"]
    }
  }

  assert {
    condition     = local.vpc_azs == tolist(["eu-central-1b", "eu-central-1c"])
    error_message = "Two GPU zones satisfy EKS, so the VPC should span only those"
  }
}

# =============================================================================
# GPU type offered in a single zone
# =============================================================================

run "adds_a_second_zone_when_one_offers_the_gpu_type" {
  command = plan

  override_data {
    target = data.aws_ec2_instance_type_offerings.gpu
    values = {
      locations = ["eu-central-1c"]
    }
  }

  assert {
    condition     = local.vpc_azs == tolist(["eu-central-1a", "eu-central-1c"])
    error_message = "EKS requires subnets in two zones, so the VPC should get a second one"
  }

  assert {
    condition     = length(local.private_subnets) == 2 && length(local.public_subnets) == 2
    error_message = "Each of the two zones should get a private and a public subnet"
  }

  assert {
    condition     = length(local.gpu_group_subnets["gpu"]) == 1
    error_message = "The GPU node group should use only the zone that offers its instance type"
  }
}

run "added_zone_offers_the_cpu_instance_type" {
  command = plan

  override_data {
    target = data.aws_ec2_instance_type_offerings.gpu
    values = {
      locations = ["eu-central-1c"]
    }
  }

  override_data {
    target = data.aws_ec2_instance_type_offerings.cpu
    values = {
      locations = ["eu-central-1b", "eu-central-1c"]
    }
  }

  assert {
    condition     = local.vpc_azs == tolist(["eu-central-1b", "eu-central-1c"])
    error_message = "The added zone should offer the CPU node group's instance type"
  }
}

run "added_zone_is_one_that_eks_supports" {
  command = plan

  override_data {
    target = data.aws_ec2_instance_type_offerings.gpu
    values = {
      locations = ["eu-central-1c"]
    }
  }

  override_data {
    target = data.aws_availability_zones.eks
    values = {
      names = ["eu-central-1b", "eu-central-1c"]
    }
  }

  assert {
    condition     = local.vpc_azs == tolist(["eu-central-1b", "eu-central-1c"])
    error_message = "The added zone should come from the zones where EKS accepts cluster subnets"
  }

  assert {
    condition     = data.aws_availability_zones.eks.exclude_zone_ids == toset(["use1-az3", "usw1-az2", "cac1-az3"])
    error_message = "The zones where EKS does not accept cluster subnets should be excluded"
  }
}

run "rejects_a_region_without_a_second_zone" {
  command = plan

  override_data {
    target = data.aws_ec2_instance_type_offerings.gpu
    values = {
      locations = ["eu-central-1c"]
    }
  }

  override_data {
    target = data.aws_ec2_instance_type_offerings.cpu
    values = {
      locations = ["eu-central-1c"]
    }
  }

  expect_failures = [terraform_data.vpc_az_validation]
}
