# SIE EKS Terraform - node group, NetworkPolicy and VPC output tests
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
# GPU node group disks
# =============================================================================

run "gpu_disk_performance_is_unset_by_default" {
  command = plan

  variables {
    gpu_node_groups = [{ name = "gpu", instance_type = "g7e.2xlarge" }]
  }

  assert {
    condition     = local.effective_gpu_groups[0].disk_iops == null && local.effective_gpu_groups[0].disk_throughput == null
    error_message = "A GPU disk should keep the IOPS and throughput that EBS gives it by default"
  }

  # Test assertions cannot read resources inside the upstream EKS module, so
  # this pins the disk arguments to the values checked in this file.
  assert {
    condition = (
      local.effective_gpu_groups != null
      && can(regex("\n              iops +=[ ]+g\\.disk_iops\n", file("eks.tf")))
      && can(regex("\n              throughput +=[ ]+g\\.disk_throughput\n", file("eks.tf")))
    )
    error_message = "The GPU node groups must take the IOPS and throughput of their disk from the group's settings"
  }
}

run "gpu_disk_performance_is_unset_for_the_single_gpu_group" {
  command = plan

  assert {
    condition     = local.effective_gpu_groups[0].disk_iops == null && local.effective_gpu_groups[0].disk_throughput == null
    error_message = "The single GPU group should keep the IOPS and throughput that EBS gives it by default"
  }
}

run "accepts_faster_gpu_disks" {
  command = plan

  variables {
    gpu_node_groups = [
      { name = "both", instance_type = "g7e.2xlarge", disk_iops = 6000, disk_throughput = 600 },
      { name = "gp3-minimum-iops", instance_type = "g7e.2xlarge", disk_iops = 3000, disk_throughput = 750 },
      { name = "gp3-maximum", instance_type = "g7e.2xlarge", disk_iops = 80000, disk_throughput = 2000 },
      { name = "io1-maximum", instance_type = "g7e.2xlarge", disk_type = "io1", disk_size_gb = 100, disk_iops = 5000 },
      { name = "io2-minimum", instance_type = "g7e.2xlarge", disk_type = "io2", disk_iops = 100 },
    ]
  }

  assert {
    condition     = jsonencode([for g in local.effective_gpu_groups : [g.disk_iops, g.disk_throughput]]) == "[[6000,600],[3000,750],[80000,2000],[5000,null],[100,null]]"
    error_message = "Every GPU node group should keep its own IOPS and throughput"
  }
}

run "rejects_throughput_without_iops" {
  command = plan

  variables {
    gpu_node_groups = [{ name = "gpu", instance_type = "g7e.2xlarge", disk_throughput = 600 }]
  }

  expect_failures = [var.gpu_node_groups]
}

run "rejects_iops_without_throughput" {
  command = plan

  variables {
    gpu_node_groups = [{ name = "gpu", instance_type = "g7e.2xlarge", disk_iops = 6000 }]
  }

  expect_failures = [var.gpu_node_groups]
}

run "rejects_io1_without_iops" {
  command = plan

  variables {
    gpu_node_groups = [{ name = "gpu", instance_type = "g7e.2xlarge", disk_type = "io1" }]
  }

  expect_failures = [var.gpu_node_groups]
}

run "rejects_io2_without_iops" {
  command = plan

  variables {
    gpu_node_groups = [{ name = "gpu", instance_type = "g7e.2xlarge", disk_type = "io2" }]
  }

  expect_failures = [var.gpu_node_groups]
}

run "rejects_throughput_beyond_the_requested_iops" {
  command = plan

  variables {
    gpu_node_groups = [{ name = "gpu", instance_type = "g7e.2xlarge", disk_iops = 4000, disk_throughput = 1001 }]
  }

  expect_failures = [var.gpu_node_groups]
}

run "rejects_throughput_below_the_gp3_minimum" {
  command = plan

  variables {
    gpu_node_groups = [{ name = "gpu", instance_type = "g7e.2xlarge", disk_iops = 3000, disk_throughput = 124 }]
  }

  expect_failures = [var.gpu_node_groups]
}

run "rejects_throughput_on_another_disk_type" {
  command = plan

  variables {
    gpu_node_groups = [{ name = "gpu", instance_type = "g7e.2xlarge", disk_type = "io2", disk_iops = 6000, disk_throughput = 600 }]
  }

  expect_failures = [var.gpu_node_groups]
}

run "rejects_iops_on_gp2" {
  command = plan

  variables {
    gpu_node_groups = [{ name = "gpu", instance_type = "g7e.2xlarge", disk_type = "gp2", disk_iops = 6000 }]
  }

  expect_failures = [var.gpu_node_groups]
}

run "rejects_iops_below_the_gp3_minimum" {
  command = plan

  variables {
    gpu_node_groups = [{ name = "gpu", instance_type = "g7e.2xlarge", disk_iops = 2999, disk_throughput = 125 }]
  }

  expect_failures = [var.gpu_node_groups]
}

run "rejects_iops_beyond_the_disk_size" {
  command = plan

  variables {
    gpu_node_groups = [{ name = "gpu", instance_type = "g7e.2xlarge", disk_size_gb = 100, disk_iops = 50001, disk_throughput = 125 }]
  }

  expect_failures = [var.gpu_node_groups]
}

run "rejects_iops_beyond_the_gp3_maximum" {
  command = plan

  variables {
    gpu_node_groups = [{ name = "gpu", instance_type = "g7e.2xlarge", disk_iops = 80001, disk_throughput = 125 }]
  }

  expect_failures = [var.gpu_node_groups]
}

run "rejects_throughput_beyond_the_gp3_maximum" {
  command = plan

  variables {
    gpu_node_groups = [{ name = "gpu", instance_type = "g7e.2xlarge", disk_iops = 80000, disk_throughput = 2001 }]
  }

  expect_failures = [var.gpu_node_groups]
}

run "rejects_fractional_iops" {
  command = plan

  variables {
    gpu_node_groups = [{ name = "gpu", instance_type = "g7e.2xlarge", disk_iops = 3000.5, disk_throughput = 125 }]
  }

  expect_failures = [var.gpu_node_groups]
}

run "rejects_fractional_throughput" {
  command = plan

  variables {
    gpu_node_groups = [{ name = "gpu", instance_type = "g7e.2xlarge", disk_iops = 3000, disk_throughput = 125.5 }]
  }

  expect_failures = [var.gpu_node_groups]
}

run "rejects_iops_beyond_the_io1_disk_size" {
  command = plan

  variables {
    gpu_node_groups = [{ name = "gpu", instance_type = "g7e.2xlarge", disk_type = "io1", disk_size_gb = 100, disk_iops = 5001 }]
  }

  expect_failures = [var.gpu_node_groups]
}

run "rejects_iops_beyond_the_io2_maximum" {
  command = plan

  variables {
    gpu_node_groups = [{ name = "gpu", instance_type = "g7e.2xlarge", disk_type = "io2", disk_iops = 256001 }]
  }

  expect_failures = [var.gpu_node_groups]
}

run "rejects_iops_below_the_io2_minimum" {
  command = plan

  variables {
    gpu_node_groups = [{ name = "gpu", instance_type = "g7e.2xlarge", disk_type = "io2", disk_iops = 99 }]
  }

  expect_failures = [var.gpu_node_groups]
}

run "rejects_iops_beyond_the_io2_disk_size" {
  command = plan

  variables {
    gpu_node_groups = [{ name = "gpu", instance_type = "g7e.2xlarge", disk_type = "io2", disk_size_gb = 20, disk_iops = 20001 }]
  }

  expect_failures = [var.gpu_node_groups]
}

run "rejects_iops_beyond_the_io1_maximum" {
  command = plan

  variables {
    gpu_node_groups = [{ name = "gpu", instance_type = "g7e.2xlarge", disk_type = "io1", disk_size_gb = 2000, disk_iops = 64001 }]
  }

  expect_failures = [var.gpu_node_groups]
}

run "rejects_iops_below_the_io1_minimum" {
  command = plan

  variables {
    gpu_node_groups = [{ name = "gpu", instance_type = "g7e.2xlarge", disk_type = "io1", disk_iops = 99 }]
  }

  expect_failures = [var.gpu_node_groups]
}

run "rejects_iops_on_st1" {
  command = plan

  variables {
    gpu_node_groups = [{ name = "gpu", instance_type = "g7e.2xlarge", disk_type = "st1", disk_iops = 3000 }]
  }

  expect_failures = [var.gpu_node_groups]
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
