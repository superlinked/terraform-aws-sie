# SIE EKS Terraform - CPU node group, NetworkPolicy and VPC output tests
#
# Run with: terraform test -filter=tests/ha_cluster.tftest.hcl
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
# CPU node group
# =============================================================================

run "defaults_keep_the_existing_configuration" {
  command = plan

  assert {
    condition = (
      var.cpu_node_group.instance_type == "t3.xlarge"
      && var.cpu_node_group.min_size == 1
      && var.cpu_node_group.max_size == 5
      && local.cpu_desired_size == 1
    )
    error_message = "The CPU node group should default to one to five t3.xlarge nodes, starting with one"
  }

  assert {
    condition     = local.vpc_cni_configuration_values == null
    error_message = "The vpc-cni add-on configuration should stay unset by default"
  }

  # Test assertions cannot read resources inside the upstream EKS module, so
  # this pins the node group arguments to the values checked in this file.
  assert {
    condition = (
      var.cpu_node_group != null
      && can(regex("\n        min_size +=[ ]+var\\.cpu_node_group\\.min_size\n", file("eks.tf")))
      && can(regex("\n        max_size +=[ ]+var\\.cpu_node_group\\.max_size\n", file("eks.tf")))
      && can(regex("\n        desired_size +=[ ]+local\\.cpu_desired_size\n", file("eks.tf")))
      && can(regex("\n        instance_types +=[ ]+\\[var\\.cpu_node_group\\.instance_type\\]\n", file("eks.tf")))
    )
    error_message = "The cpu node group must take its instance type and sizes from var.cpu_node_group"
  }
}

run "desired_size_follows_min_size" {
  command = plan

  variables {
    cpu_node_group = {
      min_size = 3
    }
  }

  assert {
    condition     = local.cpu_desired_size == 3 && var.cpu_node_group.max_size == 5
    error_message = "desired_size should default to min_size, and unset fields should keep their defaults"
  }
}

run "accepts_explicit_cpu_node_group" {
  command = plan

  variables {
    cpu_node_group = {
      instance_type = "m7i.xlarge"
      min_size      = 3
      max_size      = 9
      desired_size  = 4
    }
  }

  assert {
    condition     = local.cpu_desired_size == 4
    error_message = "An explicit desired_size should be used"
  }
}

run "rejects_arm64_cpu_instance_type" {
  command = plan

  variables {
    cpu_node_group = {
      instance_type = "m7g.xlarge"
    }
  }

  expect_failures = [var.cpu_node_group]
}

run "rejects_empty_cpu_node_group" {
  command = plan

  variables {
    cpu_node_group = {
      min_size     = 0
      desired_size = 1
    }
  }

  expect_failures = [var.cpu_node_group]
}

run "rejects_fractional_cpu_node_group_size" {
  command = plan

  variables {
    cpu_node_group = {
      min_size = 1.5
    }
  }

  expect_failures = [var.cpu_node_group]
}

run "rejects_min_size_above_max_size" {
  command = plan

  variables {
    cpu_node_group = {
      min_size = 6
    }
  }

  expect_failures = [var.cpu_node_group]
}

run "rejects_desired_size_below_min_size" {
  command = plan

  variables {
    cpu_node_group = {
      min_size     = 3
      desired_size = 2
    }
  }

  expect_failures = [var.cpu_node_group]
}

# =============================================================================
# NetworkPolicy enforcement
# =============================================================================

run "enables_network_policy_on_the_vpc_cni_addon" {
  command = plan

  variables {
    enable_network_policy = true
  }

  assert {
    condition     = module.eks.cluster_addons["vpc-cni"].configuration_values == "{\"enableNetworkPolicy\":\"true\"}"
    error_message = "enable_network_policy = true should enable the network policy agent on the vpc-cni add-on"
  }
}

run "disables_network_policy_explicitly" {
  command = plan

  variables {
    enable_network_policy = false
  }

  assert {
    condition     = module.eks.cluster_addons["vpc-cni"].configuration_values == "{\"enableNetworkPolicy\":\"false\"}"
    error_message = "enable_network_policy = false should turn the network policy agent off explicitly"
  }
}

# =============================================================================
# VPC outputs
# =============================================================================

run "exposes_the_vpc" {
  command = plan

  override_module {
    target = module.vpc
    outputs = {
      vpc_id                  = "vpc-1"
      vpc_cidr_block          = "10.20.0.0/16"
      private_subnets         = ["subnet-a", "subnet-b", "subnet-c"]
      private_route_table_ids = ["rtb-private-a", "rtb-private-b", "rtb-private-c"]
      public_route_table_ids  = ["rtb-public"]
    }
  }

  assert {
    condition     = output.vpc_id == "vpc-1" && output.vpc_cidr_block == "10.20.0.0/16"
    error_message = "vpc_id and vpc_cidr_block should describe the module's VPC"
  }

  assert {
    condition     = join(",", output.private_subnet_ids) == "subnet-a,subnet-b,subnet-c"
    error_message = "private_subnet_ids should list every private subnet"
  }

  assert {
    condition = (
      join(",", output.private_route_table_ids) == "rtb-private-a,rtb-private-b,rtb-private-c"
      && join(",", output.public_route_table_ids) == "rtb-public"
    )
    error_message = "The route table outputs should list the private and the public route tables"
  }
}
